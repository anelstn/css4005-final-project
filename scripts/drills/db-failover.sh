#!/usr/bin/env bash
# DB failover drill: stop the primary, promote the replica, point the app to it,
# measure downtime (vs RTO 4 h) and data loss (vs RPO 15 min). Run probe.sh too.
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -euo pipefail
cd "$(dirname "$0")/.."
PREFIX=${PREFIX:-ci-anel-sultanbek-1245}
ALB=$(aws ssm get-parameter --name /$PREFIX/platform/alb_dns --query Parameter.Value --output text)
REPLICA_IP=10.39.21.10
MARK="failover-marker-$(date +%s)"
curl -sk -X POST "https://$ALB/api/items" -H 'content-type: application/json' -d "{\"title\":\"$MARK\",\"description\":\"written just before the primary stops\"}"; echo
sleep 2
TARGET_ROLE=mysql-replica ./ssm-run.sh "mysql -e 'SHOW REPLICA STATUS\G' | egrep 'Seconds_Behind|Retrieved_Gtid|Executed_Gtid'"

T0=$(date +%s); echo ">>> stopping primary at $(date -Is)"
TARGET_ROLE=mysql-primary ./ssm-run.sh "systemctl stop mysql; systemctl is-active mysql || true"
echo ">>> promoting replica"
TARGET_ROLE=mysql-replica ./ssm-run.sh "/usr/local/sbin/mysql-promote; mysql -e \"SELECT @@read_only, @@super_read_only\""
aws ssm put-parameter --name "/$PREFIX/app/db_host" --value "$REPLICA_IP" --type String --overwrite >/dev/null
echo ">>> re-pointing the app (new ConfigMap -> rolling restart)"
./ssm-run.sh "campus-deploy \$(cat /opt/campus/current)"
until curl -skf --max-time 3 "https://$ALB/readyz" >/dev/null && \
      curl -skf --max-time 3 -X POST "https://$ALB/api/items" -H 'content-type: application/json' -d '{"title":"after failover"}' >/dev/null; do sleep 2; done
T1=$(date +%s)
echo ">>> writes OK on the new primary. DOWNTIME (writes) = $((T1-T0)) s  (RTO 4 h = 14400 s)"
curl -sk "https://$ALB/api/items?limit=100" | grep -q "$MARK" && echo "marker $MARK present -> data loss 0 (RPO 15 min)" || echo "MARKER MISSING"
echo "Failback: see docs/runbooks/db-failover.md"