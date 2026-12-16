variable "prefix" { type = string }
variable "app_subnet_ids" { type = list(string) }
variable "nodes_sg_id" { type = string }
variable "instance_profile" { type = string }
variable "server_type" { type = string }
variable "agent_type" { type = string }
variable "server_ip" { type = string }
variable "agent_min" { type = number }
variable "agent_desired" { type = number }
variable "agent_max" { type = number }
variable "node_scaling_cpu_target" { type = number }
variable "target_group_arns" { type = list(string) }
variable "bucket" { type = string }
variable "ecr_repository_url" { type = string }
variable "app_log_group" { type = string }
variable "node_log_group" { type = string }
variable "k3s_channel" { type = string }
variable "ssm_dependencies" { type = list(string) }
variable "lab_mode" {
  type    = bool
  default = true
}
