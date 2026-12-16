#!/usr/bin/env bash
# Run a command on the k3s server through SSM Run Command (no SSH, no open ports)
# and stream its output. Exit code = remote exit code.
#   scripts/ssm-run.sh "kubectl -n campus get pods -o wide"
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -euo pipefail
PREFIX=${PREFIX:-ci-anel-sultanbek-1245}
CMD=${1:?command}
TARGET=${TARGET_ROLE:-k3s-server}
IID=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=$PREFIX" "Name=tag:Role,Values=$TARGET" "Name=instance-state-name,Values=running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)
[ "$IID" != "None" ] || { echo "no running $TARGET instance"; exit 1; }
for PY in python3 python; do "$PY" -c 'import json' >/dev/null 2>&1 && break; done
PARAMS=$(CMD="$CMD" "$PY" -c 'import json,os; print(json.dumps({"commands": ["export KUBECONFIG=/etc/rancher/k3s/k3s.yaml PATH=/usr/local/sbin:/usr/local/bin:$PATH", os.environ["CMD"]], "executionTimeout": ["900"]}))')
CID=$(aws ssm send-command --instance-ids "$IID" --document-name AWS-RunShellScript \
  --comment "${PREFIX} run" --timeout-seconds 900 --parameters "$PARAMS" \
  --query Command.CommandId --output text)
echo "SSM command $CID on $IID ($TARGET): $CMD"
while :; do
  STATUS=$(aws ssm get-command-invocation --command-id "$CID" --instance-id "$IID" --query Status --output text 2>/dev/null || echo Pending)
  case "$STATUS" in Pending|InProgress|Delayed) sleep 5 ;; *) break ;; esac
done
aws ssm get-command-invocation --command-id "$CID" --instance-id "$IID" --query StandardOutputContent --output text
ERR=$(aws ssm get-command-invocation --command-id "$CID" --instance-id "$IID" --query StandardErrorContent --output text)
[ -n "$ERR" ] && [ "$ERR" != "None" ] && echo "--- stderr ---" && echo "$ERR"
echo "status: $STATUS"
[ "$STATUS" = "Success" ]