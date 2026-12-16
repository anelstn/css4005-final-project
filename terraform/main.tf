# CSS4005 final project — Campus Job Board platform (variant ci-anel-sultanbek-1245)
locals {
  # fixed private IPs inside the variant CIDR (agents in the ASG get DHCP addresses)
  k3s_server_ip = cidrhost(module.network.app_cidrs[0], 10) # 10.39.10.10
  db_primary_ip = cidrhost(module.network.db_cidrs[0], 10)  # 10.39.20.10
  db_replica_ip = cidrhost(module.network.db_cidrs[1], 10)  # 10.39.21.10
  app_supernet  = cidrsubnet(var.vpc_cidr, 7, 5)            # 10.39.10.0/23 = both app subnets
  db_supernet   = cidrsubnet(var.vpc_cidr, 7, 10)           # 10.39.20.0/23 = both db subnets
  # MySQL host patterns (address/netmask)
  mysql_host = {
    app = "${cidrhost(local.app_supernet, 0)}/${cidrnetmask(local.app_supernet)}"
    db  = "${cidrhost(local.db_supernet, 0)}/${cidrnetmask(local.db_supernet)}"
  }
}

resource "aws_ebs_encryption_by_default" "this" {
  enabled = true
}

module "network" {
  source   = "./modules/network"
  prefix   = var.prefix
  vpc_cidr = var.vpc_cidr
  azs      = var.azs
  nat_mode = var.nat_mode
}

module "security" {
  source        = "./modules/security"
  prefix        = var.prefix
  vpc_id        = module.network.vpc_id
  public_cidrs  = module.network.public_cidrs
  app_cidrs     = module.network.app_cidrs
  db_cidrs      = module.network.db_cidrs
  db_subnet_ids = module.network.db_subnet_ids
}

module "storage" {
  source                = "./modules/storage"
  prefix                = var.prefix
  region                = var.region
  backup_retention_days = var.backup_retention_days
}

module "registry" {
  source = "./modules/registry"
  prefix = var.prefix
}

module "iam" {
  source               = "./modules/iam"
  prefix               = var.prefix
  lab_mode             = var.lab_mode
  lab_role_name        = var.lab_role_name
  lab_instance_profile = var.lab_instance_profile
  bucket_arn           = module.storage.bucket_arn
  ecr_repository_arn   = module.registry.repository_arn
  github_repository    = var.github_repository
}

module "secrets" {
  source              = "./modules/secrets"
  prefix              = var.prefix
  db_password_length  = var.db_password_length
  password_min_length = var.password_min_length
  db_primary_ip       = local.db_primary_ip
}

module "monitoring" {
  source             = "./modules/monitoring"
  prefix             = var.prefix
  lab_mode           = var.lab_mode
  alert_email        = var.alert_email
  alert_cpu_pct      = var.alert_cpu_pct
  alert_5xx_per_min  = var.alert_5xx_per_min
  monthly_budget_usd = var.monthly_budget_usd
  log_retention_days = var.backup_retention_days
  asg_name           = module.cluster.asg_name
  server_id          = module.cluster.server_id
  alb_arn_suffix     = module.loadbalancer.alb_arn_suffix
  tg_arn_suffix      = module.loadbalancer.target_group_arn_suffix
  db_instance_ids    = { primary = module.database.primary_id, replica = module.database.replica_id }
}

module "database" {
  source                  = "./modules/database"
  providers               = { aws = aws, aws.untagged = aws.untagged }
  prefix                  = var.prefix
  azs                     = var.azs
  db_subnet_ids           = module.network.db_subnet_ids
  db_sg_id                = module.security.db_sg_id
  instance_profile        = module.iam.db_instance_profile
  instance_type           = var.db_instance_type
  data_volume_gb          = var.db_data_volume_gb
  primary_ip              = local.db_primary_ip
  replica_ip              = local.db_replica_ip
  app_net                 = local.mysql_host.app
  db_net                  = local.mysql_host.db
  bucket                  = module.storage.bucket_name
  backup_retention_days   = var.backup_retention_days
  password_min_length     = var.password_min_length
  password_require_symbol = var.password_require_symbol
  dlm_role_arn            = module.iam.dlm_role_arn
  enable_dlm              = !var.lab_mode
  log_group               = "/${var.prefix}/db"
  ssm_dependencies        = module.secrets.parameter_arns
  # the NAT route must exist before the VMs install packages
  depends_on = [module.network]
}

module "loadbalancer" {
  source            = "./modules/loadbalancer"
  prefix            = var.prefix
  vpc_id            = module.network.vpc_id
  public_subnet_ids = module.network.public_subnet_ids
  alb_sg_id         = module.security.alb_sg_id
  logs_bucket       = module.storage.logs_bucket_name
}

module "cluster" {
  source                  = "./modules/cluster"
  prefix                  = var.prefix
  app_subnet_ids          = module.network.app_subnet_ids
  nodes_sg_id             = module.security.nodes_sg_id
  instance_profile        = module.iam.node_instance_profile
  server_type             = var.k3s_server_type
  agent_type              = var.k3s_agent_type
  server_ip               = local.k3s_server_ip
  agent_min               = var.agent_min
  agent_desired           = var.agent_desired
  agent_max               = var.agent_max
  node_scaling_cpu_target = var.node_scaling_cpu_target
  target_group_arns       = [module.loadbalancer.target_group_arn]
  lab_mode                = var.lab_mode
  bucket                  = module.storage.bucket_name
  ecr_repository_url      = module.registry.repository_url
  app_log_group           = "/${var.prefix}/app"
  node_log_group          = "/${var.prefix}/nodes"
  k3s_channel             = var.k3s_channel
  ssm_dependencies        = module.secrets.parameter_arns
  depends_on              = [module.network]
}

# Non-secret platform facts for CI and the drill scripts
resource "aws_ssm_parameter" "platform" {
  for_each = {
    alb_dns        = module.loadbalancer.alb_dns_name
    ecr_repository = module.registry.repository_url
    bucket         = module.storage.bucket_name
    asg_name       = module.cluster.asg_name
  }
  name  = "/${var.prefix}/platform/${each.key}"
  type  = "String"
  value = each.value
}
