# Personal variant: CSS4005 final project. No secrets in this file.
prefix                  = "ci-anel-sultanbek-1245"
theme                   = "campus-job-board"
vpc_cidr                = "10.39.0.0/16"
traffic_pattern         = "steady"
rpo_minutes             = 15
rto_minutes             = 240
monthly_budget_usd      = 25
db_engine               = "mysql"
clickhouse_required     = false
cluster_type            = "k3s-on-autoscaled-vms"
hpa_cpu_target          = 70
password_min_length     = 13
password_require_symbol = true
alert_cpu_pct           = 70
alert_5xx_per_min       = 10
backup_retention_days   = 14

# Platform settings
region                  = "us-east-1"
azs                     = ["us-east-1a", "us-east-1b"]
owner_tag               = "anel-sultanbek"
app_owner               = "Anel Sultanbek (S23070171)"
lab_mode                = true # set false on an own AWS account
nat_mode                = "instance"
db_password_length      = 24
node_scaling_cpu_target = 60
alert_email             = "anel.sultanbek@narxoz.kz" # set your e-mail here, or pass -var alert_email=... at apply
github_repository       = ""                         # e.g. your-github-user/css4005-final-project (own account + OIDC only)
