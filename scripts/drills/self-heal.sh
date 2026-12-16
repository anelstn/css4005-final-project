#!/usr/bin/env bash
# Self-healing: kill one app pod, then terminate one agent VM. Kubernetes recreates
# the pod, the ASG replaces the VM, the ALB keeps serving (run probe.sh meanwhile).
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -euo pipefail
cd "$(dirname "$0")/.."
PREFIX=${PREFIX:-ci-anel-sultanbek-1245}
./ssm-run.sh "P=\$(kubectl -n campus get pod -l app=campus-jobs -o jsonpath='{.items[0].metadata.name}'); echo killing \$P; kubectl -n campus delete pod \$P --wait=false; sleep 15; kubectl -n campus get pods -o wide"
IID=$(aws ec2 describe-instances --filters "Name=tag:Name,Values=$PREFIX-k3s-agent" "Name=instance-state-name,Values=running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)
echo ">>> terminating agent $IID at $(date -Is)"
aws ec2 terminate-instances --instance-ids "$IID" >/dev/null
ASG=$(aws ssm get-parameter --name /$PREFIX/platform/asg_name --query Parameter.Value --output text)
for i in $(seq 1 40); do
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[0].Instances[].[InstanceId,AvailabilityZone,LifecycleState,HealthStatus]' --output text
  echo "--- $(date +%T)"; sleep 15
done