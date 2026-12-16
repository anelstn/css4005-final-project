output "node_instance_profile" {
  value = var.lab_mode ? var.lab_instance_profile : aws_iam_instance_profile.instance["node"].name
}
output "db_instance_profile" {
  value = var.lab_mode ? var.lab_instance_profile : aws_iam_instance_profile.instance["db"].name
}
output "dlm_role_arn" {
  value = var.lab_mode ? data.aws_iam_role.lab[0].arn : aws_iam_role.dlm[0].arn
}
output "ci_role_arn" {
  value = try(aws_iam_role.ci[0].arn, null)
}
output "policy_json" {
  description = "Least-privilege policies (attached on an own account; documented for Learner Lab)"
  value = {
    node = jsondecode(data.aws_iam_policy_document.node.json)
    db   = jsondecode(data.aws_iam_policy_document.db.json)
    ci   = jsondecode(data.aws_iam_policy_document.ci.json)
  }
}