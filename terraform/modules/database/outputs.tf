output "primary_id" { value = aws_instance.db["primary"].id }
output "replica_id" { value = aws_instance.db["replica"].id }
output "primary_ip" { value = aws_instance.db["primary"].private_ip }
output "replica_ip" { value = aws_instance.db["replica"].private_ip }
output "data_volume_ids" { value = { for k, v in aws_ebs_volume.data : k => v.id } }