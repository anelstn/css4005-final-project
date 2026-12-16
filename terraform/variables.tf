# ---------------- personal variant (values live in terraform.tfvars) ----------------
variable "prefix" {
  description = "resource_prefix from the variant: in every resource name and the Project tag"
  type        = string
}
variable "theme" {
  description = "Variant theme (APP_NAME and what the items are)"
  type        = string
}
variable "vpc_cidr" {
  type = string
  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && endswith(var.vpc_cidr, "/16")
    error_message = "vpc_cidr must be a /16 (variant 10.X.0.0/16)."
  }
}
variable "traffic_pattern" {
  type = string
  validation {
    condition     = contains(["steady", "spiky", "scheduled-peaks"], var.traffic_pattern)
    error_message = "traffic_pattern must be steady, spiky or scheduled-peaks."
  }
}
variable "rpo_minutes" { type = number }
variable "rto_minutes" { type = number }
variable "monthly_budget_usd" { type = number }
variable "db_engine" {
  type = string
  validation {
    condition     = var.db_engine == "mysql"
    error_message = "This platform implements the mysql variant."
  }
}
variable "clickhouse_required" { type = bool }
variable "cluster_type" {
  type = string
  validation {
    condition     = var.cluster_type == "k3s-on-autoscaled-vms"
    error_message = "This platform implements k3s-on-autoscaled-vms."
  }
}
variable "hpa_cpu_target" { type = number }
variable "password_min_length" { type = number }
variable "password_require_symbol" { type = bool }
variable "alert_cpu_pct" { type = number }
variable "alert_5xx_per_min" { type = number }
variable "backup_retention_days" { type = number }

# ---------------- platform settings (no secrets here) ----------------
variable "region" {
  type    = string
  default = "us-east-1"
}
variable "azs" {
  description = "Two availability zones"
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}
variable "owner_tag" {
  type    = string
  default = "student"
}
variable "app_owner" {
  description = "Shown by the app on / and /info"
  type        = string
}
variable "lab_mode" {
  description = "true = AWS Academy Learner Lab: use LabRole/LabInstanceProfile, no IAM role creation, no Budgets"
  type        = bool
  default     = true
}
variable "lab_role_name" {
  type    = string
  default = "LabRole"
}
variable "lab_instance_profile" {
  type    = string
  default = "LabInstanceProfile"
}
variable "nat_mode" {
  description = "instance = one small NAT EC2 instance (cheap); gateway = one managed NAT Gateway"
  type        = string
  default     = "instance"
  validation {
    condition     = contains(["instance", "gateway"], var.nat_mode)
    error_message = "nat_mode must be instance or gateway."
  }
}
variable "k3s_server_type" {
  type    = string
  default = "t3.small"
}
variable "k3s_agent_type" {
  type    = string
  default = "t3.small"
}
variable "db_instance_type" {
  type    = string
  default = "t3.micro"
}
variable "agent_min" {
  type    = number
  default = 2
}
variable "agent_desired" {
  type    = number
  default = 2
}
variable "agent_max" {
  type    = number
  default = 4
}
variable "node_scaling_cpu_target" {
  description = "ASG target tracking (steady traffic: a modest target just below the CPU alarm)"
  type        = number
  default     = 60
}
variable "db_data_volume_gb" {
  type    = number
  default = 10
}
variable "db_password_length" {
  type    = number
  default = 24
}
variable "alert_email" {
  description = "E-mail for SNS alarm notifications (confirm the subscription mail)"
  type        = string
  default     = ""
}
variable "github_repository" {
  description = "owner/repo, used for the GitHub OIDC trust policy (own account only)"
  type        = string
  default     = ""
}
variable "k3s_channel" {
  type    = string
  default = "v1.33"
}