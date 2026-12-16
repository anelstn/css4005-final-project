#!/usr/bin/env bash
# Node failure drill: cordon + drain one agent, show pods rescheduled, uncordon.
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -euo pipefail
cd "$(dirname "$0")/.."
NODE=${1:-}
./ssm-run.sh "kubectl get nodes -L topology.kubernetes.io/zone,campus/role; kubectl -n campus get pods -o wide"
[ -n "$NODE" ] || NODE=$(./ssm-run.sh "kubectl get nodes -l campus/role=worker -o jsonpath='{.items[0].metadata.name}'" | head -2 | tail -1)
echo ">>> draining $NODE at $(date -Is)"
./ssm-run.sh "kubectl cordon $NODE && kubectl drain $NODE --ignore-daemonsets --delete-emptydir-data --timeout=180s; sleep 20; kubectl -n campus get pods -o wide; kubectl get nodes"
read -rp "evidence captured? press Enter to uncordon $NODE "
./ssm-run.sh "kubectl uncordon $NODE && kubectl get nodes"