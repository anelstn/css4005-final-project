# Every credential is generated here and stored ONLY as SSM Parameter Store
# SecureString (Learner Lab fallback for Secrets Manager, ADR-0005).
# Values are never Terraform outputs. They do exist in the state file, which is
# why state lives in an encrypted, private, versioned S3 bucket (terraform/bootstrap).

locals {
  db_users = ["admin", "app_rw", "app_ro", "repl"]
}

resource "random_password" "db" {
  for_each = toset(local.db_users)
  length   = var.db_password_length
  special  = true
  # no quotes, backslash, $ or backtick: safe inside shell heredocs and SQL literals
  override_special = "!#%*()-_=+[]{}<>:?.,"
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2

  lifecycle {
    precondition {
      condition     = var.db_password_length >= var.password_min_length
      error_message = "db_password_length must be >= the variant password_min_length."
    }
  }
}

resource "random_password" "secret_key" {
  length  = 48
  special = false
}

resource "random_password" "k3s_token" {
  length  = 48
  special = false
}

resource "random_password" "grafana" {
  length           = 20
  special          = true
  override_special = "!#%*-_=+:?."
  min_special      = 2
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
}

resource "aws_ssm_parameter" "db" {
  for_each    = random_password.db
  name        = "/${var.prefix}/db/${each.key}_password"
  description = "MySQL ${each.key} password"
  type        = "SecureString"
  value       = each.value.result
}

resource "aws_ssm_parameter" "secret_key" {
  name  = "/${var.prefix}/app/secret_key"
  type  = "SecureString"
  value = random_password.secret_key.result
}

resource "aws_ssm_parameter" "k3s_token" {
  name        = "/${var.prefix}/k3s/token"
  description = "k3s cluster join token, read by nodes at boot"
  type        = "SecureString"
  value       = random_password.k3s_token.result
}

resource "aws_ssm_parameter" "grafana" {
  name  = "/${var.prefix}/monitoring/grafana_admin_password"
  type  = "SecureString"
  value = random_password.grafana.result
}

# Not a secret: where the app finds the writable database. The failover script
# changes it, so Terraform does not fight that change.
resource "aws_ssm_parameter" "db_host" {
  name  = "/${var.prefix}/app/db_host"
  type  = "String"
  value = var.db_primary_ip
  lifecycle {
    ignore_changes = [value]
  }
}