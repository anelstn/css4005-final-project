# CSS4005 Final Project Report

> Variant `ci-anel-sultanbek-1245` · Campus Job Board on AWS.
> Lines marked **📸 EVIDENCE** must be replaced with the screenshot / output from the live
> platform before exporting to PDF (the command that produces each one is given).
> `scripts/evidence.sh` collects most outputs into `evidence/<timestamp>/`.

## 0. Cover

| | |
|---|---|
| Student | Anel Sultanbek, student ID: **S23070171** |
| Course / stream | CSS4005-ENG-_ |
| Track | AWS — AWS Academy Learner Lab (`lab_mode = true`; design also supports an own account) |
| Region / zones | `us-east-1`, zones `us-east-1a`, `us-east-1b` |
| Repository | `https://github.com/<you>/<repo>` (public) |
| Demo video (if torn down) | _link_ |
| Submission date | _date_ |

## 1. Variant applied

| Field | My value | Where it is applied (file / screenshot) |
|---|---|---|
| theme | campus job board | `APP_NAME="Campus Job Board"`, `ITEM_LABEL="job postings"` in [k8s/app/configmap.yaml](k8s/app/configmap.yaml); items are job postings (`loadtest/seed-jobs.sh`). 📸 home page + `/info` |
| resource_prefix | `ci-anel-sultanbek-1245` | all names (`${var.prefix}-…`) + `Project` tag via `default_tags` in [terraform/versions.tf](terraform/versions.tf). 📸 EC2 list filtered by tag |
| vpc_cidr | `10.39.0.0/16` | [modules/network](terraform/modules/network/main.tf): 6 subnets `10.39.{0,1,10,11,20,21}.0/24`. 📸 `evidence/…/subnets.txt` |
| traffic_pattern | steady | ASG target tracking 60 % + HPA 70 % with 300 s scale-down window (ADR-0003); [loadtest/steady.js](loadtest/steady.js) |
| rpo | 15 min | replication (seconds) + binlogs shipped every 5 min + hourly dumps (DLM 4 h snapshots on an own account; Learner Lab denies DLM) ([mysql-userdata](terraform/modules/database/mysql-userdata.sh.tftpl)) |
| rto | 4 h | restore drill _N_ s, failover drill _N_ s (§7) |
| monthly_budget_usd | 25 | `aws_budgets_budget` 50/80/100 % ([modules/monitoring](terraform/modules/monitoring/main.tf)) on own account; Learner Lab: spend counter screenshot (§13) |
| db_engine | mysql | MySQL 8.0 primary `10.39.20.10` (1a) + replica `10.39.21.10` (1b) |
| clickhouse_required | no | not deployed; `CLICKHOUSE_URL` unset |
| cluster | k3s-on-autoscaled-vms | k3s server + agents ASG `ci-anel-sultanbek-1245-k3s-agents-asg` (min 2, 2 AZs) ([modules/cluster](terraform/modules/cluster/main.tf)) |
| hpa_cpu_target | 70 | [k8s/app/hpa.yaml](k8s/app/hpa.yaml) `averageUtilization: 70` |
| password_min_length | 13 | MySQL `validate_password.length=13`, app `PASSWORD_MIN_LENGTH=13`, CI `tests/test_variant_policy.py` |
| password_require_symbol | yes | MySQL `special_char_count=1`, app `PASSWORD_REQUIRE_SYMBOL=true`, CI test |
| alert_cpu_pct | 70 | alarms `…-k3s-agents-cpu-above-70`, `…-k3s-server-cpu-above-70` |
| alert_5xx_per_min | 10 | alarm `…-5xx-above-10-per-min` (Target + ELB 5xx, 60 s sum) |
| backup_retention_days | 14 | DLM retain 14 days, S3 lifecycle `backups/` expire 14 d, `binlog_expire_logs_seconds=1209600`, log retention 14 d |

## 2. Architecture

### 2.1 Diagram
See [docs/architecture.md](docs/architecture.md) (Mermaid; export to PNG for the PDF).
Zones 1a/1b; public `10.39.0.0/24`, `10.39.1.0/24` (ALB, NAT instance); app `10.39.10.0/24`,
`10.39.11.0/24` (k3s server 10.39.10.10 + agents ASG); db `10.39.20.0/24`, `10.39.21.0/24` (MySQL
primary/replica on separate EBS); S3 bucket `ci-anel-sultanbek-1245-files`; ECR
`ci-anel-sultanbek-1245/campus-jobs`; SSM Parameter Store `/ci-anel-sultanbek-1245/*`; CloudWatch
(logs, alarms, dashboard, SNS); GitHub Actions → ECR + SSM Run Command.

### 2.2 Shared responsibility
**AWS:** physical data centres, hypervisor, the EC2/EBS/S3/ALB/SSM/ECR/CloudWatch services
themselves, their availability and durability, the ALB's patching and TLS implementation, KMS.
**Me (because these are IaaS VMs):** guest OS hardening and patching (unattended-upgrades on Ubuntu,
dnf-automatic on the NAT), k3s versions, the network design (SGs, NACLs, routes), IAM policies,
secret generation/rotation, encryption settings, container image contents and scanning, the app.
**Self-hosting MySQL moves to me** what RDS would do: installation, minor-version patching,
replication setup and monitoring, backups (dumps, binlogs, snapshots), restore testing, failover
and failback, disk sizing and alarms, password policy configuration.

### 2.3 Architecture Decision Records (≥ 4)
Six ADRs in [docs/adr](docs/adr), each Context → Decision → Alternatives → Consequences:
1. [ADR-0001](docs/adr/0001-cluster-k3s-on-autoscaled-vms.md) k3s on autoscaled VMs, ALB → Traefik (vs EKS, LB controller)
2. [ADR-0002](docs/adr/0002-single-nat-instance.md) one NAT instance for both zones (vs NAT Gateway per AZ)
3. [ADR-0003](docs/adr/0003-scaling-for-steady-traffic.md) scaling for steady traffic
4. [ADR-0004](docs/adr/0004-tls-self-signed.md) self-signed TLS in ACM (vs domain + ACM)
5. [ADR-0005](docs/adr/0005-identity-secrets-learner-lab.md) instance roles + SSM Parameter Store, Learner Lab fallback
6. [ADR-0006](docs/adr/0006-mysql-gtid-async-replication.md) MySQL GTID async replication + binlog shipping (vs semi-sync, Group Replication)

## 3. Networking

| Tier | Zone | CIDR | Route table |
|---|---|---|---|
| public | us-east-1a | 10.39.0.0/24 | `ci-anel-sultanbek-1245-rt-public`: 0.0.0.0/0 → IGW |
| public | us-east-1b | 10.39.1.0/24 | same |
| app | us-east-1a | 10.39.10.0/24 | `ci-anel-sultanbek-1245-rt-private`: 0.0.0.0/0 → NAT instance ENI; S3 prefix list → gateway endpoint |
| app | us-east-1b | 10.39.11.0/24 | same |
| db | us-east-1a | 10.39.20.0/24 | same + NACL `ci-anel-sultanbek-1245-db-nacl` |
| db | us-east-1b | 10.39.21.0/24 | same + NACL |

**Security groups** ([modules/security](terraform/modules/security/main.tf)):

| SG | Rule | Source / destination | Port | Why |
|---|---|---|---|---|
| alb-sg | in | 0.0.0.0/0 | 443 | public HTTPS entry point (only public ingress) |
| alb-sg | in | 0.0.0.0/0 | 80 | redirect to HTTPS only |
| alb-sg | out | **k3s-nodes-sg** | 80 | to Traefik ingress |
| k3s-nodes-sg | in | **alb-sg** | 80 | only the ALB reaches the ingress |
| k3s-nodes-sg | in | k3s-nodes-sg | 6443/tcp | agents → k3s API |
| k3s-nodes-sg | in | k3s-nodes-sg | 8472/udp | flannel VXLAN |
| k3s-nodes-sg | in | k3s-nodes-sg | 10250/tcp | kubelet / metrics-server |
| k3s-nodes-sg | in | k3s-nodes-sg | 80/tcp | servicelb forwarding between nodes |
| k3s-nodes-sg | out | 0.0.0.0/0 | all | egress via NAT/S3 endpoint (ECR, SSM, apt, MySQL) |
| db-sg | in | **k3s-nodes-sg** | 3306 | app tier only |
| db-sg | in | db-sg | 3306 | replication primary ↔ replica |
| db-sg | out | 0.0.0.0/0 | all | patches, SSM, S3 backups via NAT/endpoint |
| nat-sg | in | app + db subnet CIDRs | all | traffic to be NATed (not a tier-chaining rule) |
| default SG | — | — | — | emptied by `aws_default_security_group` |

No port 22 anywhere; no 0.0.0.0/0 inbound except the ALB on 80/443.

**Second layer — NACL on db subnets** (stateless, implicit deny): deny all from public subnets
(rules 90/91); allow 3306 from app subnets (100/101) and db subnets (200/201); allow ephemeral
1024-65535 return traffic (400/410). Outbound: ephemeral to app subnets, all to db subnets,
443/80/53/123 for patching/SSM. Why: even a mis-edited SG cannot open MySQL to the public tier.

**Evidence: DB unreachable**
📸 EVIDENCE: `nc -zv -w 3 10.39.20.10 3306` from your PC (no route; private IP) and
`curl -v telnet://<ALB-DNS>:3306` (timeout); from the public tier: `TARGET_ROLE=… ` not
possible because the NAT has no SSM role → use VPC Reachability Analyzer
(source = NAT instance ENI, destination = primary ENI, port 3306 → *Not reachable*, blocked by
`db-sg` and NACL rule 90). From the app tier the same check succeeds (`kubectl exec … nc -zv 10.39.20.10 3306`).

## 4. Compute, Linux and the Kubernetes cluster

**Templates and startup scripts** (no manual steps, no secrets inside):
* `ci-anel-sultanbek-1245-k3s-server-lt` → [k3s-server.sh.tftpl](terraform/modules/cluster/k3s-server.sh.tftpl)
* `ci-anel-sultanbek-1245-k3s-agent-lt` → [k3s-agent.sh.tftpl](terraform/modules/cluster/k3s-agent.sh.tftpl)
* `ci-anel-sultanbek-1245-mysql-{primary,replica}-lt` → [mysql-userdata.sh.tftpl](terraform/modules/database/mysql-userdata.sh.tftpl)

The token / DB passwords are fetched from SSM at boot with the instance role. IMDSv2 required.

**Hardening:** Ubuntu 24.04 with `unattended-upgrades` (security patches daily); app container runs
as UID 10001, read-only root FS, all capabilities dropped, seccomp RuntimeDefault, namespace
enforces Pod Security `restricted`; MySQL runs as `mysql`; backup/metrics jobs run as system user
`dbops` (MySQL `auth_socket`, no password) with `NoNewPrivileges`, `ProtectSystem=strict`; k3s
`--secrets-encryption`. Remote access only via **SSM Session Manager** (no key pair, no port 22).
📸 EVIDENCE: `systemctl status k3s`, `systemctl status mysql`, `ss -tulpn` on server and DB
(`scripts/evidence.sh` → `server-host.txt`, `db-primary-host.txt`).

**Cluster:** 📸 EVIDENCE `kubectl get nodes -L topology.kubernetes.io/zone,campus/role` — expected:
server in us-east-1a (`control-plane`) + ≥ 2 agents (instance-id names) in 1a and 1b (`worker`).

**Workload** ([k8s/app](k8s/app)): Deployment `campus-jobs`, 2+ replicas, requests 100m/128Mi,
limits 500m/256Mi, startup+liveness `/healthz`, readiness `/readyz`, non-root; required node affinity
`campus/role=worker`; `topologySpreadConstraints` on `topology.kubernetes.io/zone` (maxSkew 1,
DoNotSchedule, `nodeTaintsPolicy: Honor` so a drained zone stops counting); PDB minAvailable 1;
NetworkPolicy (only kube-system/Traefik and monitoring may reach :8000). Service ClusterIP → Ingress
(Traefik) → ALB. ConfigMap `campus-config` (non-secret); Secret `campus-secrets` created by
[campus-sync-secrets](deploy/node/campus-sync-secrets) from SSM at deploy time, mounted as files
(`SECRET_KEY_FILE`, `DB_PASSWORD_FILE`, mode 0440 group 10001). Image pulled from ECR with the
`ecr-pull` secret built from the node role ([campus-ecr-secret](deploy/node/campus-ecr-secret), every 6 h).

**HPA:** 📸 EVIDENCE `kubectl -n campus get hpa` → `cpu: x%/70%`, MIN 2, MAX 8.

**Rolling update + rollback:** strategy maxUnavailable 0 / maxSurge 1, preStop 8 s.
📸 EVIDENCE: `kubectl -n campus rollout history deploy/campus-jobs` (change-cause shows each SHA),
`scripts/drills/probe.sh` during a deploy showing `fail=0`, and the *rollback* workflow run.

**Node / zone drill:** `scripts/drills/node-drain.sh` and `scripts/drills/zone-failure.sh us-east-1a`.
📸 EVIDENCE: pods before/after (`-o wide`), node list, probe summary. Record user impact: _N failed
requests / N s_.

## 5. Load balancing and auto scaling
* ALB `ci-anel-sultanbek-1245-alb` in both public subnets; listeners 443 (TLS 1.3/1.2 policy, cert in
  ACM) → TG `…-ingress-tg` (port 80, instances = ASG agents); 80 → 301 to 443. Health check
  `GET /readyz` → 200 every 15 s through Traefik and the Service (DB + S3 reachable). Access logs →
  `s3://ci-anel-sultanbek-1245-alb-logs/alb/`.
* Pods: HPA 70 %. Nodes: ASG target tracking `ASGAverageCPUUtilization = 60` (just below the 70 %
  alarm). Both fit **steady** traffic (ADR-0003).
* Load test: `docker run --rm -i -e BASE_URL=https://<ALB> grafana/k6 run - < loadtest/steady.js`
  (20 rps → 150 rps plateau 12 min → 20 rps). 📸 EVIDENCE: k6 summary, Grafana *HPA replicas* panel,
  CloudWatch dashboard (requests, latency, *Agents in ASG*).
* Self-healing: `scripts/drills/self-heal.sh` (delete a pod, terminate an agent VM). 📸 EVIDENCE.
* HTTPS: self-signed (ADR-0004). 📸 EVIDENCE: browser warning + `curl -vk https://<ALB>/info` showing TLSv1.3.

## 6. Storage
* Bucket `ci-anel-sultanbek-1245-files`: versioning on; SSE-KMS (`aws/s3`, bucket key); Block Public
  Access (4×true); `BucketOwnerEnforced`; TLS-only bucket policy. Lifecycle ([storage](terraform/modules/storage/main.tf)):
  `items/` → STANDARD_IA 30 d → GLACIER_IR 90 d, noncurrent expire 30 d; `backups/` expire 14 d;
  releases 60 d; abort multipart 7 d. 📸 EVIDENCE `aws s3api get-bucket-lifecycle-configuration`.
* Presigned URLs: `GET /api/items/{id}/attachment` → 307 to a SigV4 URL valid **300 s**
  (`/attachment/url` returns it as JSON). 📸 EVIDENCE: download works, same URL after 5 min →
  `AccessDenied: Request has expired`.
* DB data on a separate encrypted gp3 volume `…-mysql-{primary,replica}-data` at `/var/lib/mysql`
  (root disk separate). DLM policy every 4 h, retain 14 days on an own account (`enable_dlm`); the Learner Lab denies `dlm:CreateLifecyclePolicy`, so there the hourly dumps + 5-min binlogs in S3 are the backup. 📸 EVIDENCE `lsblk -f`.

## 7. Self-hosted database
* MySQL 8.0 (Ubuntu 24.04 package), primary `10.39.20.10` us-east-1a, replica `10.39.21.10`
  us-east-1b, GTID async replication, replica `super_read_only`. 📸 `SHOW REPLICA STATUS\G`
  (`Replica_IO_Running: Yes`, `Seconds_Behind_Source: 0`) + dashboard *replication lag*.
* ClickHouse: not required by the variant.
* Roles: `admin` (ALL on `campus`, localhost + db subnets only, not used by the app); `app_rw`
  (SELECT/INSERT/UPDATE/DELETE + CREATE/ALTER/INDEX for the app's startup DDL, from `10.39.10.0/23`
  only); `app_ro` (SELECT); `repl` (REPLICATION SLAVE from db subnets); `dbops` (auth_socket, backup).
  Denied actions: `scripts/drills/db-checks.sh` → app_rw `DROP TABLE items` → *ERROR 1142 DROP command
  denied*; app_rw `CREATE USER` → *1227 Access denied*; app_ro `INSERT` → *1142 INSERT command denied*. 📸
* Password policy: `component_validate_password`, `length=13`, `policy=MEDIUM`, `special_char_count=1`.
  `CREATE USER … IDENTIFIED BY 'Short1!'` → *ERROR 1819 Your password does not satisfy the current
  policy requirements*. App: `POST /api/admin/check-password {"password":"Short1!"}` → `ok:false`. 📸
* Backups vs RPO 15 min: replication (seconds) for node loss; binlogs shipped every **5 min** and
  hourly dumps to S3 for loss of both nodes / logical errors; DLM snapshots every 4 h. Worst case ≤ 5 min.
* **Restore test** (`scripts/drills/restore-test.sh`): newest dump → fresh DB `campus_restore_test`,
  row counts equal. Duration: **_N_ s** vs RTO 4 h. 📸
* **Failover drill** (`scripts/drills/db-failover.sh`): stop primary → promote replica → SSM
  `db_host` → rolling restart. Write downtime **_N_ s** vs RTO 4 h; marker row present → data loss 0
  vs RPO 15 min. 📸

| | Self-hosted MySQL on EC2 (this build) | Amazon RDS for MySQL |
|---|---|---|
| Backups | my scripts: dumps, binlogs, DLM; I test restores | automated snapshots + PITR (to the second), retention setting |
| Patching | unattended-upgrades + my maintenance | managed minor upgrades in a maintenance window |
| Failover | scripted, manual trigger, minutes, failback by hand | Multi-AZ automatic, ~1–2 min, DNS endpoint unchanged |
| Monitoring | CW agent + custom lag metric + my alarms | Enhanced Monitoring, Performance Insights built in |
| Cost (2 × t3.micro + 2 × 10 GB) | ≈ $15 + $1.6 /month | db.t3.micro Multi-AZ ≈ $25 + storage /month |
| Effort | high, needs DBA skills | low |

Conclusion: RDS for production teams that value time and reliable failover; self-hosted when you
need full control (versions, plugins, OS access), extreme cost control, or learning — as here.

## 8. Identity and secrets
* Learner Lab: instances use `LabInstanceProfile` (role creation blocked). The least-privilege policies
  I would attach are code in [modules/iam](terraform/modules/iam/main.tf) and printed by
  `terraform output -json iam_policy_json` (📸 paste JSON): **node** role reads only
  `/ci-anel-sultanbek-1245/{app,k3s,monitoring}/*` + `db/app_rw_password`, R/W only `items/*`, read
  `platform/*`, pulls only its ECR repo, writes only its log groups; **db** role reads `db/*`, writes
  `backups/mysql/*`; **ci** role pushes to its repo, uploads releases, `ssm:SendCommand` only to
  instances tagged `Role=k3s-server`. With `lab_mode=false` Terraform creates them (+ GitHub OIDC).
  Gap: `LabRole` allows far more than these (documented, ADR-0005).
* Secret store: SSM SecureString `db/{admin,app_rw,app_ro,repl}_password`, `app/secret_key` (48
  chars), `k3s/token`, `monitoring/grafana_admin_password` — generated with `random_password`.
  Delivery: VMs at boot via instance role into env of the process (MySQL) / k3s service env file
  (0600 root); pods at deploy via Kubernetes Secret → files.
* No secret in git (gitleaks on full history, green), user data (rendered templates contain only
  parameter names), images (Trivy secret scanner), outputs (none are secret). State contains them →
  encrypted, versioned, private S3 backend with lock file; never committed (`.gitignore`).
* Rotation (`scripts/rotate-app-rw.sh`): new value in SSM → `ALTER USER … RETAIN CURRENT PASSWORD`
  → sync Secret + rolling restart → `DISCARD OLD PASSWORD`. Zero downtime. 📸 (stretch: done once).

## 9. Containers and CI/CD
* Image: multi-stage, `python:3.12-slim`, OS upgrade, non-root UID 10001, HEALTHCHECK. ECR repo
  immutable tags (`<git-sha-12>`), scan on push, lifecycle keep 20.
* Pipeline [ci.yml](.github/workflows/ci.yml): `lint-test` (ruff, pytest incl. variant password policy,
  pip-audit) ‖ `secret-scan` (gitleaks) ‖ `iac` (terraform fmt/validate, Trivy config, kubeconform)
  → `build-scan-push` (Trivy image, fail on CRITICAL; push; ECR scan gate) → `deploy` (upload
  manifests, `campus-deploy <sha>` via SSM, `kubectl rollout status` — fails and auto-undoes if
  readiness does not pass; smoke test checks `/info.git_sha` through the ALB).
  📸 a green run + a red run blocked by a check (e.g. push a branch with a fake key → gitleaks fails).
* Rollback: [rollback.yml](.github/workflows/rollback.yml) (`rollout undo` or a given tag). 📸
* CI auth: Learner Lab → short-lived session credentials in GitHub Secrets (renewed each lab session;
  they expire within hours). Own account → GitHub OIDC role `ci-anel-sultanbek-1245-github-ci-role`
  restricted to `main`/`production`, no stored keys. Deploy reaches the private cluster through
  **SSM Run Command** (no public k3s API, no SSH).

## 10. Security checks — findings table

| Check | Tool | Finding | Severity | Status (fixed / accepted + why) |
|---|---|---|---|---|
| Secret scan | gitleaks (full history) | _fill from run_ (expected: none) | — | build fails on any finding |
| Image scan | Trivy / ECR | _fill from run_ (e.g. OS CVEs without fix) | _ | CRITICAL fixed by `apt-get upgrade` in Dockerfile; unfixed HIGH accepted (no patch upstream) |
| IaC scan | Trivy config | ALB SG 0.0.0.0/0:443/80 (AWS-0107) | CRITICAL | accepted: only public entry point |
| IaC scan | Trivy config | SG egress 0.0.0.0/0 (AWS-0104) | CRITICAL | accepted: private subnets behind NAT; needed for patches/ECR/SSM |
| IaC scan | Trivy config | NACL ephemeral return 0.0.0.0/0 (AWS-0105) | CRITICAL | accepted: stateless NACL needs return traffic; SG layer still closed |
| IaC scan | Trivy config | public ALB (AWS-0053) | HIGH | accepted: by design |
| IaC scan | Trivy config | SNS topic not encrypted (AWS-0095) | HIGH | accepted: CloudWatch cannot publish with `aws/sns` key; CMK costs $1/month |
| IaC scan | Trivy config | S3 not using CMK (AWS-0132) | HIGH | accepted: SSE-KMS with AWS-managed key; CMK would cost $1/month |
| IaC scan | Trivy config | Fluent Bit runs as root, hostPath | MEDIUM | accepted: must read root-owned `/var/log`, read-only mount |
| Password policy | MySQL + app + CI | weak passwords rejected in all three; 200 generated passwords pass | — | fixed (enforced) |
| Network review | manual | table §3; no 22, no public DB | — | fixed |
| Storage review | manual | BPA on all buckets, SSE on S3/EBS (default encryption on) | — | fixed |
| IAM review | manual | LabRole broader than needed | MEDIUM | accepted (Learner Lab), policies in code |
| TLS | manual | self-signed cert | LOW | accepted, ADR-0004 |

## 11. Infrastructure as Code
```
terraform/ (root: versions, variables, main, outputs, terraform.tfvars, backend.hcl.example)
├── bootstrap/            state bucket
└── modules/ network · security · iam · secrets · storage · registry · database · cluster · loadbalancer · monitoring
k8s/app (kustomize, applied by CI) · k8s/platform (rendered by Terraform, auto-applied by k3s)
```
State: S3 `ci-anel-sultanbek-1245-tfstate` (SSE-KMS, versioning, BPA, TLS-only, `use_lockfile`).
`terraform fmt -check` + `validate` run in CI. Reproducibility: `time terraform destroy` → _N min_,
`time terraform apply` → _N min_, then a CI deploy → app healthy. 📸

## 12. Monitoring and logging
* CloudWatch dashboard `ci-anel-sultanbek-1245-platform`: ALB requests / 5xx / p50-p95, node CPU &
  memory, agents in ASG + healthy targets, MySQL replication lag / connections / data disk, app
  requests by status (Logs Insights), alarm panel. Grafana dashboard (as code in
  [k8s/platform/monitoring.yaml](k8s/platform/monitoring.yaml)): RED from `/metrics`, HPA replicas,
  pod restarts, pods per node, items_total, db_up. 📸 both.
* Alarms → SNS email: agents CPU > 70 %, server CPU > 70 %, 5xx > 10/min, unhealthy targets > 0,
  p95 > 1 s, replication lag > 60 s, data disk > 80 % (×2). 📸 one firing → OK (e.g. stop the replica's
  `mysql` 3 min → lag alarm; or `kubectl scale deploy campus-jobs --replicas=0` → unhealthy + 5xx).
* Logs: Fluent Bit DaemonSet → `/ci-anel-sultanbek-1245/app`; MySQL error log + bootstrap logs via
  CloudWatch agent → `/…/db`, `/…/nodes`. Saved query `ci-anel-sultanbek-1245/follow-one-request_id`:
  the app uses the ALB `X-Amzn-Trace-Id` as `request_id`, so one id is found in the ALB access log
  (`s3://…-alb-logs/alb/…`, field `trace_id`) and in the app logs. 📸 both.

## 13. High availability, Well-Architected and cost
**Zone drill:** _results: time, pods moved, failed requests_. Note: the single k3s server and the
NAT live in 1a (ADR-0001/0002) — running pods keep serving if 1a fails, but the control plane and
egress do not; documented trade-off.

**Well-Architected**
* *Operational excellence:* everything as code (Terraform modules, manifests, dashboards, alarms),
  runbooks and drill scripts, immutable deploys with change-cause history, SSM instead of SSH.
* *Security:* layered network (SG references + NACL + NetworkPolicy), IMDSv2, least-privilege
  policies, secrets only in SSM and generated, encryption at rest (EBS default, S3 SSE-KMS, k3s
  secrets) and in transit (TLS 1.2/1.3), restricted Pod Security, scans in CI.
* *Reliability:* 2 AZs for ALB, agents and DB; probes + PDB + zero-unavailability rollouts; ASG
  self-healing; replication + 5-min binlogs + snapshots; tested restore and failover within RTO.
* *Performance efficiency:* HPA + ASG target tracking sized for steady load; load test results
  (_p95 = … ms at 150 rps_); S3 endpoint avoids NAT hops.
* *Cost optimization:* NAT instance instead of NAT Gateway, free S3 endpoint, burstable instances,
  lifecycle to IA/Glacier IR, 14-day retention everywhere, run-and-destroy workflow.
* *Sustainability:* small right-sized instances, scale-in after load, old images/logs/backups expire,
  platform destroyed when not in use.

**Cost** (us-east-1 on-demand, 24/7, 730 h — AWS Pricing Calculator 📸):

| Item | Monthly |
|---|---|
| 3 × t3.small (k3s server + 2 agents) | $45.55 |
| 2 × t3.micro (MySQL) | $15.18 |
| 1 × t3.micro (NAT; t3.nano was OOM-killed) | $7.59 |
| ALB (1 LCU avg) | $22.27 |
| Public IPv4 (NAT 1 + ALB 2) | $10.95 |
| EBS gp3 ~108 GB + snapshots | $9.50 |
| S3, ECR, CloudWatch (within free tier), SSM standard | ~$1 |
| **Total 24/7** | **≈ $112 / month** |

24/7 is above the $25 cap, so the platform runs only while I build/test/demo (≈ $0.15/h → e.g.
100 h ≈ $15) and is destroyed after each session. Actual spend: 📸 _Learner Lab spend counter /
Cost Explorer: $…_. Budget alert at $25 (50/80/100 %) on an own account; Learner Lab has no Budgets → spend counter.
Optimizations: (1) NAT instance instead of NAT Gateway (−$29/month); (2) S3 gateway endpoint (no NAT
data charges for backups/images); (3) destroy/apply per session (−85 %); (4) would apply: t4g ARM
instances (≈ −20 %, t4g.small free trial until 31 Dec 2026), Spot for agents, scheduled ASG scale-to-zero
at night; (5) lifecycle to STANDARD_IA/GLACIER_IR and 14-day retention.

**Teardown proof:** `terraform destroy` + `terraform -chdir=bootstrap destroy`, then 📸 empty
EC2/VPC/S3 consoles and `aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=ci-anel-sultanbek-1245` → `[]`.

## 14. Reflection
* Hardest problem: _e.g. making the agents join reliably and the ALB health check pass before the
  first deploy without an ASG replacement loop — solved by EC2 health checks for the ASG and
  readiness-gated ALB targets (ADR-0001)._
* Next time: 3 k3s servers (HA control plane), semi-sync replication or an orchestrator for automatic
  DB failover, a real domain with ACM, per-pod IAM, Spot agents, OpenTelemetry tracing.
* Sources and tools: course template and assignment; AWS docs (VPC, ALB, DLM, SSM, ECR); k3s docs;
  MySQL 8.0 reference manual (GTID replication, validate_password, dual passwords); Fluent Bit docs;
  Terraform AWS provider docs. AI assistant (Claude) helped draft Terraform modules, scripts and this
  report skeleton; I reviewed, deployed, tested and can explain every file.
