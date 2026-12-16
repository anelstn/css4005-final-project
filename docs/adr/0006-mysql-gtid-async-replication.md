# ADR-0006: self-hosted MySQL 8 with GTID async replication + binlog shipping

**Status:** accepted · **Variant:** `db_engine = mysql`, `rpo = 15 min`, `rto = 4 h`, `backup_retention_days = 14`

## Context
RDS is not allowed. I need a primary and a replica in different AZs, RPO ≤ 15 min, RTO ≤ 4 h.

## Decision
* MySQL 8.0 (Ubuntu 24.04) on two `t3.micro` VMs: primary `10.39.20.10` (us-east-1a), replica
  `10.39.21.10` (us-east-1b), **GTID-based asynchronous replication** (`SOURCE_AUTO_POSITION=1`),
  replica `super_read_only`. Data on a separate encrypted gp3 volume mounted at `/var/lib/mysql`.
* Backups (all retained 14 days): `mysqldump` hourly → S3; **binlogs rotated and shipped to S3
  every 5 min**; DLM **EBS snapshots every 4 h**.
* Failover is manual-by-script (`scripts/drills/db-failover.sh`): promote replica, switch
  `/…/app/db_host` in SSM, rolling restart.

## Alternatives
* Semi-synchronous replication (no committed-transaction loss, adds write latency; plugin setup).
* Group Replication / InnoDB Cluster (automatic failover; needs 3 nodes → over budget).
* Orchestrator / ProxySQL for automatic failover (extra VMs).

## Consequences
* (+) RPO: replica lag is seconds; worst case (both nodes lost) ≤ 5 min of binlogs → within 15 min.
* (+) RTO: scripted failover takes minutes, restore from dump minutes → far inside 4 h.
* (−) Async: a transaction committed on the primary in the last second before a crash can be lost.
* (−) Failback requires rebuilding the old primary as a replica (runbook).