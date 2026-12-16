variable "prefix" { type = string }
variable "vpc_id" { type = string }
variable "public_cidrs" { type = list(string) }
variable "app_cidrs" { type = list(string) }
variable "db_cidrs" { type = list(string) }
variable "db_subnet_ids" { type = list(string) }