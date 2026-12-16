output "app_url" { value = "https://${module.loadbalancer.alb_dns_name}" }
output "alb_dns_name" { value = module.loadbalancer.alb_dns_name }
output "vpc_id" { value = module.network.vpc_id }
output "subnets" {
  value = {
    public = zipmap(var.azs, module.network.public_cidrs)
    app    = zipmap(var.azs, module.network.app_cidrs)
    db     = zipmap(var.azs, module.network.db_cidrs)
  }
}
output "k3s_server_id" { value = module.cluster.server_id }
output "agents_asg" { value = module.cluster.asg_name }
output "mysql" {
  value = {
    primary = { id = module.database.primary_id, ip = module.database.primary_ip }
    replica = { id = module.database.replica_id, ip = module.database.replica_ip }
  }
}
output "bucket" { value = module.storage.bucket_name }
output "ecr_repository" { value = module.registry.repository_url }
output "ci_role_arn" { value = module.iam.ci_role_arn }
output "dashboard" { value = module.monitoring.dashboard_name }
output "iam_policy_json" { value = module.iam.policy_json }
output "ssm_session_server" { value = "aws ssm start-session --target ${module.cluster.server_id}" }