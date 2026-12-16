# Variant cluster = k3s-on-autoscaled-vms:
#   * 1 k3s server (control plane) from a launch template, fixed private IP
#   * k3s agents = Auto Scaling Group (min 2, 2 AZs) from a launch template that
#     joins the cluster at boot with the token read from SSM (never hard-coded)
data "aws_region" "current" {}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

locals {
  repo_root    = "${path.root}/.."
  node_scripts = fileset("${local.repo_root}/deploy/node", "*")
  manifests    = fileset("${local.repo_root}/k8s/platform", "*.yaml")
  common_vars = {
    region       = data.aws_region.current.region
    prefix       = var.prefix
    bucket       = var.bucket
    server_ip    = var.server_ip
    k3s_channel  = var.k3s_channel
    ecr_repo     = var.ecr_repository_url
    app_log_grp  = var.app_log_group
    node_log_grp = var.node_log_group
  }
}

# ---------- node scripts + cluster add-ons delivered through the bucket ----------
resource "aws_s3_object" "node_script" {
  for_each = local.node_scripts
  bucket   = var.bucket
  key      = "platform/node/${each.value}"
  source   = "${local.repo_root}/deploy/node/${each.value}"
  etag     = filemd5("${local.repo_root}/deploy/node/${each.value}")
}

resource "aws_s3_object" "manifest" {
  for_each     = local.manifests
  bucket       = var.bucket
  key          = "platform/manifests/campus-${each.value}"
  content      = templatefile("${local.repo_root}/k8s/platform/${each.value}", local.common_vars)
  content_type = "application/yaml"
}

# ---------- k3s server ----------
resource "aws_launch_template" "server" {
  name          = "${var.prefix}-k3s-server-lt"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.server_type
  iam_instance_profile {
    name = var.instance_profile
  }
  vpc_security_group_ids = [var.nodes_sg_id]
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2 # pods (Fluent Bit, Grafana) use the node role via IMDSv2
    instance_metadata_tags      = "enabled"
  }
  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size = 20
      volume_type = "gp3"
      encrypted   = true
    }
  }
  user_data = base64encode(templatefile("${path.module}/k3s-server.sh.tftpl", local.common_vars))
  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.prefix}-k3s-server", Role = "k3s-server" }
  }
  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${var.prefix}-k3s-server-root" }
  }
}

resource "aws_instance" "server" {
  subnet_id  = var.app_subnet_ids[0]
  private_ip = var.server_ip
  launch_template {
    id      = aws_launch_template.server.id
    version = aws_launch_template.server.latest_version
  }
  tags = { Name = "${var.prefix}-k3s-server", Role = "k3s-server" }
  lifecycle {
    ignore_changes = [launch_template]
  }
  depends_on = [aws_s3_object.node_script, aws_s3_object.manifest, terraform_data.secrets_ready]
}

resource "terraform_data" "secrets_ready" {
  input = var.ssm_dependencies
}

# ---------- k3s agents (ASG) ----------
resource "aws_launch_template" "agent" {
  name          = "${var.prefix}-k3s-agent-lt"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.agent_type
  iam_instance_profile {
    name = var.instance_profile
  }
  vpc_security_group_ids = [var.nodes_sg_id]
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
    instance_metadata_tags      = "enabled"
  }
  monitoring {
    enabled = false # basic 5-min metrics are free; target tracking works with them
  }
  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size = 20
      volume_type = "gp3"
      encrypted   = true
    }
  }
  user_data = base64encode(templatefile("${path.module}/k3s-agent.sh.tftpl", local.common_vars))
  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.prefix}-k3s-agent", Role = "k3s-agent" }
  }
  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${var.prefix}-k3s-agent-root" }
  }
}

resource "aws_autoscaling_group" "agents" {
  name                = "${var.prefix}-k3s-agents-asg"
  min_size            = var.agent_min
  desired_capacity    = var.agent_desired
  max_size            = var.agent_max
  vpc_zone_identifier = var.app_subnet_ids
  target_group_arns   = var.target_group_arns
  # EC2 checks: a node is replaced when the VM is broken. App health (/readyz) is
  # handled by Kubernetes probes + ALB target health, so a not-yet-deployed app
  # never causes a node replacement loop.
  health_check_type         = "EC2"
  health_check_grace_period = 600
  default_instance_warmup   = 300
  capacity_rebalance        = false

  launch_template {
    id      = aws_launch_template.agent.id
    version = aws_launch_template.agent.latest_version
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  enabled_metrics = ["GroupDesiredCapacity", "GroupInServiceInstances", "GroupTotalInstances"]

  tag {
    key                 = "Name"
    value               = "${var.prefix}-k3s-agent"
    propagate_at_launch = true
  }
  tag {
    key                 = "Project"
    value               = var.prefix
    propagate_at_launch = true
  }

  depends_on = [aws_instance.server]
}

# steady traffic -> one modest target-tracking policy on average CPU (ADR-0003)
resource "aws_autoscaling_policy" "cpu" {
  name                   = "${var.prefix}-agents-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.agents.name
  policy_type            = "TargetTrackingScaling"
  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value     = var.node_scaling_cpu_target
    disable_scale_in = false
  }
}