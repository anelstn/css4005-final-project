output "parameter_path" { value = "/${var.prefix}" }
output "parameter_arns" {
  value = concat(
    [for p in aws_ssm_parameter.db : p.arn],
    [aws_ssm_parameter.secret_key.arn, aws_ssm_parameter.k3s_token.arn, aws_ssm_parameter.grafana.arn, aws_ssm_parameter.db_host.arn]
  )
}