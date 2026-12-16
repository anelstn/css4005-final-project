# Runbook: MySQL failover and failback

## Failover (primary lost) — `scripts/drills/db-failover.sh`
1. Confirm the primary is down (`aws ec2 describe-instance-status`, alarm `replication-lag`).
2. Promote: `TARGET_ROLE=mysql-replica scripts/ssm-run.sh /usr/local/sbin/mysql-promote`
3. Switch the app: `aws ssm put-parameter --name /ci-anel-sultanbek-1245/app/db_host --value 10.39.21.10 --overwrite`
4. Roll the pods: `scripts/ssm-run.sh 'campus-deploy $(cat /opt/campus/current)'`
5. Verify `/readyz` and a write through the ALB. Record the time.

## Failback (rebuild the old primary as the new replica)
1. On the old primary: `systemctl stop mysql`; keep its volume snapshot for forensics.
2. `mysqldump --single-transaction --source-data=1 --set-gtid-purged=ON --all-databases` on the new primary
   (or restore the newest dump + binlogs from S3) into the old node after `RESET BINARY LOGS AND GTIDS`.
3. `CHANGE REPLICATION SOURCE TO SOURCE_HOST='10.39.21.10', SOURCE_AUTO_POSITION=1 …; START REPLICA;`
   set `super_read_only=ON`.
4. Optionally swap roles back in a maintenance window (same steps in reverse), or simply
   swap the IPs in `terraform.tfvars`-free way: keep 10.39.21.10 as primary and update ADR.

## Point-in-time recovery (logical corruption)
Newest dump before the incident from `s3://…/backups/mysql/dump/`, then
`mysqlbinlog --stop-datetime=… s3-downloaded mysql-bin.* | mysql` (binlogs every 5 min).