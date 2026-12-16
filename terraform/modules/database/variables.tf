variable "prefix" { type = string }
variable "azs" { type = list(string) }
variable "db_subnet_ids" { type = list(string) }
variable "db_sg_id" { type = string }
variable "instance_profile" { type = string }
variable "instance_type" { type = string }
variable "data_volume_gb" { type = number }
variable "primary_ip" { type = string }
variable "replica_ip" { type = string }
variable "app_net" {
  description = "app tier as MySQL host pattern, e.g. 10.39.10.0/255.255.254.0"
  type        = string
}
variable "db_net" {
  description = "db tier as MySQL host pattern, e.g. 10.39.20.0/255.255.254.0"
  type        = string
}
variable "bucket" { type = string }
variable "backup_retention_days" { type = number }
variable "password_min_length" { type = number }
variable "password_require_symbol" { type = bool }
variable "dlm_role_arn" { type = string }
variable "log_group" { type = string }
variable "ssm_dependencies" {
  description = "SSM parameter ARNs that must exist before the VMs boot"
  type        = list(string)
}
variable "enable_dlm" {
  type    = bool
  default = true
}
