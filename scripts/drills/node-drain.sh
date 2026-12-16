#!/usr/bin/env bash
# Node failure drill: cordon + drain one agent, show pods rescheduled, uncordon.
set -euo pipefail
cd "$(dirname "$0")/.."
NODE=${1:-}
./ssm-run.sh "kubectl get nodes -L topology.kubernetes.io/zone,campus/role; kubectl -n campus get pods -o wide"
[ -n "$NODE" ] || NODE=$(./ssm-run.sh "kubectl get nodes -l campus/role=worker -o jsonpath='{.items[0].metadata.name}'" | head -2 | tail -1)
echo ">>> draining $NODE at $(date -Is)"
./ssm-run.sh "kubectl cordon $NODE && kubectl drain $NODE --ignore-daemonsets --delete-emptydir-data --timeout=180s; sleep 20; kubectl -n campus get pods -o wide; kubectl get nodes"
read -rp "evidence captured? press Enter to uncordon $NODE "
./ssm-run.sh "kubectl uncordon $NODE && kubectl get nodes"