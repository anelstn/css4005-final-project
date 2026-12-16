terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      configuration_aliases = [aws.untagged]
    }
  }
}

data "aws_region" "current" {}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

locals {
  nodes = {
    primary = { az = var.azs[0], subnet = var.db_subnet_ids[0], ip = var.primary_ip, server_id = 1 }
    replica = { az = var.azs[1], subnet = var.db_subnet_ids[1], ip = var.replica_ip, server_id = 2 }
  }
}

# One launch template per DB role: the VM comes up fully configured from it.
resource "aws_launch_template" "db" {
  for_each      = local.nodes
  name          = "${var.prefix}-mysql-${each.key}-lt"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.instance_type

  iam_instance_profile {
    name = var.instance_profile
  }

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size           = 10
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  user_data = base64encode(templatefile("${path.module}/mysql-userdata.sh.tftpl", {
    region         = data.aws_region.current.region
    prefix         = var.prefix
    role           = each.key
    server_id      = each.value.server_id
    primary_ip     = var.primary_ip
    app_net        = var.app_net
    db_net         = var.db_net
    bucket         = var.bucket
    retention_days = var.backup_retention_days
    pw_min_length  = var.password_min_length
    pw_symbols     = var.password_require_symbol ? 1 : 0
    log_group      = var.log_group
  }))

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.prefix}-mysql-${each.key}", Role = "mysql-${each.key}" }
  }
  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${var.prefix}-mysql-${each.key}-root" }
  }
}

resource "aws_instance" "db" {
  for_each               = local.nodes
  subnet_id              = each.value.subnet
  private_ip             = each.value.ip
  vpc_security_group_ids = [var.db_sg_id] # here, not in the LT: subnet_id + private_ip + LT SGs = RunInstances 400

  launch_template {
    id      = aws_launch_template.db[each.key].id
    version = aws_launch_template.db[each.key].latest_version
  }

  tags = { Name = "${var.prefix}-mysql-${each.key}", Role = "mysql-${each.key}" }

  lifecycle {
    ignore_changes = [launch_template] # new LT versions do not silently replace the DB VMs
  }
  depends_on = [terraform_data.secrets_ready]
}

resource "terraform_data" "secrets_ready" {
  input = var.ssm_dependencies
}

# Separate, encrypted data disk: survives instance replacement, snapshotted by DLM.
resource "aws_ebs_volume" "data" {
  for_each          = local.nodes
  availability_zone = each.value.az
  size              = var.data_volume_gb
  type              = "gp3"
  encrypted         = true
  tags = {
    Name     = "${var.prefix}-mysql-${each.key}-data"
    Snapshot = "${var.prefix}-mysql-data"
  }
}

resource "aws_volume_attachment" "data" {
  for_each    = local.nodes
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.data[each.key].id
  instance_id = aws_instance.db[each.key].id
}

# Scheduled snapshots of the data disks, kept for backup_retention_days.
# provider = aws.untagged: Learner Lab denies dlm:TagResource, and default_tags would
# tag the policy. Snapshots themselves still get tags via tags_to_add / copy_tags.
# Learner Lab denies dlm:CreateLifecyclePolicy entirely -> enable_dlm = false there;
# backups then rely on the hourly mysqldump + 5-min binlog shipping to S3 (RPO 15 min).
resource "aws_dlm_lifecycle_policy" "mysql" {
  count              = var.enable_dlm ? 1 : 0
  provider           = aws.untagged
  description        = "${var.prefix} MySQL data disk snapshots"
  execution_role_arn = var.dlm_role_arn
  state              = "ENABLED"

  policy_details {
    resource_types = ["VOLUME"]
    target_tags    = { Snapshot = "${var.prefix}-mysql-data" }

    schedule {
      name = "every-4h-keep-${var.backup_retention_days}d"
      create_rule {
        interval      = 4
        interval_unit = "HOURS"
        times         = ["00:00"]
      }
      retain_rule {
        interval      = var.backup_retention_days
        interval_unit = "DAYS"
      }
      copy_tags = true
      tags_to_add = {
        Project = var.prefix
        Type    = "dlm-mysql-data"
      }
    }
  }
}
