#!/usr/bin/env bash
# Zone failure drill: take ZONE out of the cluster (drain its agents and remove its
# subnet from the ASG) -> pods reschedule to the other zone, ALB keeps serving.
#   scripts/drills/zone-failure.sh us-east-1a          # fail the zone
#   scripts/drills/zone-failure.sh --restore           # put both subnets back
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -euo pipefail
cd "$(dirname "$0")/.."
PREFIX=${PREFIX:-ci-anel-sultanbek-1245}
ASG=$(aws ssm get-parameter --name /$PREFIX/platform/asg_name --query Parameter.Value --output text)
subnet() { aws ec2 describe-subnets --filters "Name=tag:Name,Values=$PREFIX-app-$1" --query 'Subnets[0].SubnetId' --output text; }
if [ "${1:-}" = "--restore" ]; then
  aws autoscaling update-auto-scaling-group --auto-scaling-group-name "$ASG" \
    --vpc-zone-identifier "$(subnet us-east-1a),$(subnet us-east-1b)"
  echo "both app subnets restored; the ASG rebalances across zones"; exit 0
fi
ZONE=${1:?zone to fail, e.g. us-east-1a}
OTHER=$([ "$ZONE" = us-east-1a ] && echo us-east-1b || echo us-east-1a)
T0=$(date +%s); echo ">>> zone $ZONE down at $(date -Is)"
./ssm-run.sh "for n in \$(kubectl get nodes -l topology.kubernetes.io/zone=$ZONE,campus/role=worker -o name); do kubectl cordon \$n; kubectl drain \$n --ignore-daemonsets --delete-emptydir-data --timeout=180s; done; sleep 15; kubectl -n campus get pods -o wide"
aws autoscaling update-auto-scaling-group --auto-scaling-group-name "$ASG" --vpc-zone-identifier "$(subnet "$OTHER")"
echo ">>> ASG now only in $OTHER; it replaces the $ZONE agents there (watch: aws autoscaling describe-auto-scaling-groups)"
./ssm-run.sh "kubectl get nodes -L topology.kubernetes.io/zone; kubectl -n campus get pods -o wide"
echo "elapsed $(( $(date +%s)-T0 ))s — check probe.sh output for user-visible errors"