#!/usr/bin/env bash
# Collects the kubectl/AWS evidence the report asks for into evidence/<timestamp>/.
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -uo pipefail
cd "$(dirname "$0")/.."
PREFIX=${PREFIX:-ci-anel-sultanbek-1245}
OUT=evidence/$(date +%Y%m%d-%H%M%S); mkdir -p "$OUT"
run() { echo "### $1" | tee -a "$OUT/$2.txt"; scripts/ssm-run.sh "$1" >> "$OUT/$2.txt" 2>&1; }
run "kubectl get nodes -o wide -L topology.kubernetes.io/zone,campus/role" cluster
run "kubectl -n campus get deploy,rs,pods,svc,ingress,hpa,pdb -o wide" cluster
run "kubectl -n campus rollout history deploy/campus-jobs" cluster
run "kubectl -n campus describe hpa campus-jobs" cluster
run "kubectl -n monitoring get pods -o wide; kubectl -n logging get pods -o wide" cluster
run "systemctl status k3s --no-pager | head -15; ss -tulpn" server-host
TARGET_ROLE=mysql-primary scripts/ssm-run.sh "systemctl status mysql --no-pager | head -12; ss -tulpn; lsblk -f; df -h /var/lib/mysql; systemctl list-timers 'mysql-*' --no-pager" > "$OUT/db-primary-host.txt" 2>&1
TARGET_ROLE=mysql-replica scripts/ssm-run.sh "mysql -e 'SHOW REPLICA STATUS\G'" > "$OUT/db-replica.txt" 2>&1
aws ec2 describe-subnets --filters Name=tag:Project,Values=$PREFIX --query 'Subnets[].[Tags[?Key==`Name`]|[0].Value,CidrBlock,AvailabilityZone]' --output table > "$OUT/subnets.txt"
aws ec2 describe-security-groups --filters Name=tag:Project,Values=$PREFIX --output json > "$OUT/security-groups.json"
aws ec2 describe-network-acls --filters Name=tag:Project,Values=$PREFIX --output json > "$OUT/nacl.json"
aws ec2 describe-route-tables --filters Name=tag:Project,Values=$PREFIX --output table > "$OUT/route-tables.txt"
B=$PREFIX-files
{ aws s3api get-bucket-versioning --bucket $B; aws s3api get-public-access-block --bucket $B; aws s3api get-bucket-encryption --bucket $B; aws s3api get-bucket-lifecycle-configuration --bucket $B; } > "$OUT/bucket.json"
aws ec2 describe-snapshots --owner-ids self --filters Name=tag:Project,Values=$PREFIX --query 'Snapshots[].[SnapshotId,VolumeId,StartTime,State]' --output table > "$OUT/snapshots.txt"
aws s3 ls "s3://$B/backups/mysql/" --recursive | tail -20 > "$OUT/backups.txt"
aws ecr describe-images --repository-name $PREFIX/campus-jobs --query 'imageDetails[].[imageTags[0],imagePushedAt,imageScanStatus.status]' --output table > "$OUT/ecr.txt"
aws cloudwatch describe-alarms --alarm-name-prefix $PREFIX --query 'MetricAlarms[].[AlarmName,StateValue,Threshold]' --output table > "$OUT/alarms.txt"
echo "evidence written to $OUT"