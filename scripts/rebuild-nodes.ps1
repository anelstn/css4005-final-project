# Re-creates the k3s server, both MySQL VMs and the k3s agents so that their
# boot scripts run again (use after the NAT was fixed / when a first boot had no internet).
# Run from the terraform folder:  powershell -ExecutionPolicy Bypass -File ..\scripts\rebuild-nodes.ps1
$ErrorActionPreference = "Stop"
terraform apply -auto-approve `
  '-replace=module.cluster.aws_instance.server' `
  '-replace=module.database.aws_instance.db[\"primary\"]' `
  '-replace=module.database.aws_instance.db[\"replica\"]'
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# Learner Lab denies StartInstanceRefresh: terminate the agents, the ASG launches new ones
$ids = aws ec2 describe-instances --filters "Name=tag:aws:autoscaling:groupName,Values=ci-anel-sultanbek-1245-k3s-agents-asg" "Name=instance-state-name,Values=pending,running" --query "Reservations[].Instances[].InstanceId" --output text
if ($ids) { aws ec2 terminate-instances --instance-ids ($ids -split "\s+") | Out-Null }
Write-Host "Done. Wait ~8 minutes, then check the nodes (GUIDE step 4.5)."
