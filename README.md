# Campus Job Board — a production-shaped platform on AWS

CSS4005 Cloud Infrastructure Construction · final project · variant **`ci-anel-sultanbek-1245`**

A small FastAPI service that stores **campus job postings** (title, description, attachment such as
a job description PDF), deployed on a platform I designed and built from code: a 3-tier VPC over two
availability zones, a **k3s Kubernetes cluster on an Auto Scaling Group**, a **self-hosted MySQL
primary + replica**, S3 with presigned downloads, SSM-managed secrets, CloudWatch monitoring,
and a GitHub Actions pipeline that scans, ships and rolls back.

> Everything is Terraform + manifests: `terraform apply` builds it, `terraform destroy` removes it.


## Architecture at a glance

```
Internet ─443/80─▶ ALB (2 AZ, self-signed TLS, health /readyz)
                     │ :80 (SG ref)
          ┌──────────┴──────────┐
   app 10.39.10.0/24      app 10.39.11.0/24        k3s server 10.39.10.10 + agents in ASG (min 2)
   Traefik → Service → pods (HPA 70 %, zone spread, probes, non-root)
          │ 3306 (SG ref)        │
   db 10.39.20.0/24 ──GTID──▶ db 10.39.21.0/24     MySQL 8 primary → replica, data on separate EBS
          │                                         dumps hourly + binlogs every 5 min → S3, DLM snapshots 4 h
   NAT instance (egress) · S3 gateway endpoint · SSM Parameter Store · CloudWatch · ECR
```
Full diagram: [docs/architecture.md](docs/architecture.md) · decisions: [docs/adr](docs/adr) · report: [REPORT.md](REPORT.md)

## My variant

| Field | Value | Where |
|---|---|---|
| theme | campus job board | `k8s/app/configmap.yaml` (`APP_NAME`, `ITEM_LABEL`) |
| resource_prefix | `ci-anel-sultanbek-1245` | every name + `Project` tag (`terraform/versions.tf` default_tags) |
| vpc_cidr | `10.39.0.0/16` | `terraform/modules/network` |
| traffic_pattern | steady | HPA + ASG target tracking, `loadtest/steady.js` |
| rpo / rto | 15 min / 4 h | binlog shipping 5 min, replication, drills |
| monthly_budget_usd | 25 | `aws_budgets_budget` (own account) / Learner Lab spend counter |
| db_engine | mysql | `terraform/modules/database` |
| clickhouse_required | no | — |
| cluster | k3s-on-autoscaled-vms | `terraform/modules/cluster` |
| hpa_cpu_target | 70 | `k8s/app/hpa.yaml` |
| password policy | min 13, symbol required | MySQL `validate_password`, app checker, `tests/test_variant_policy.py` |
| alert_cpu_pct / alert_5xx_per_min | 70 / 10 | `terraform/modules/monitoring` |
| backup_retention_days | 14 | DLM, S3 lifecycle, binlog expiry, log retention |

All variant values live in one file: [`terraform/terraform.tfvars`](terraform/terraform.tfvars).

## Repository map

```
app/                    FastAPI service (+ presigned S3 downloads, ALB trace id as request_id, variant password rule)
tests/                  pytest: app + variant policy (password generator vs policy, HPA target, presign expiry)
terraform/              root module + terraform.tfvars (variant), S3 backend with lock file
  bootstrap/            encrypted/versioned state bucket
  modules/network       VPC, 6 subnets, IGW, NAT instance|gateway, route tables, S3 endpoint
  modules/security      SG chain ALB→nodes→db by reference + NACL on db subnets
  modules/iam           least-privilege roles/policies (own account) or LabInstanceProfile (Learner Lab)
  modules/secrets       random_password → SSM SecureString
  modules/storage       S3 bucket (versioning, lifecycle, BPA, SSE-KMS, TLS-only) + ALB log bucket
  modules/registry      ECR (immutable tags, scan on push, lifecycle)
  modules/database      MySQL launch templates + startup script, data EBS, DLM snapshots
  modules/cluster       k3s server + agent launch templates, ASG, target tracking
  modules/loadbalancer  ALB, target group (/readyz), HTTPS listener, self-signed cert in ACM
  modules/monitoring    log groups, saved queries, 8 alarms, dashboard, SNS, budget
deploy/node/            scripts installed on the k3s server (deploy, secret sync, ECR pull secret, node GC)
k8s/app/                Deployment, Service, Ingress, HPA, PDB, NetworkPolicy, ConfigMap (kustomize)
k8s/platform/           Prometheus, kube-state-metrics, Grafana (dashboards as code), Fluent Bit
.github/workflows/      ci.yml (lint→test→scan→build→push→deploy), rollback.yml
scripts/                ssm-run.sh, evidence.sh, rotate-app-rw.sh, drills/ (probe, node, zone, self-heal, DB failover, restore)
loadtest/               k6 steady scenario, seed data
docs/                   architecture, ADRs, runbooks
```

## Deploy it

Prereqs: Terraform ≥ 1.10, AWS CLI v2 + Session Manager plugin, Git Bash. On Windows:
`winget install Amazon.AWSCLI Amazon.SessionManagerPlugin Hashicorp.Terraform`.

```bash
# credentials: Learner Lab → AWS Details → copy into ~/.aws/credentials (expires each session)
terraform -chdir=terraform/bootstrap init && terraform -chdir=terraform/bootstrap apply
cp terraform/backend.hcl.example terraform/backend.hcl
cd terraform && terraform init -backend-config=backend.hcl
terraform apply -var alert_email=you@example.com      # ~10–12 min
terraform output app_url
```
Then push to `main`: GitHub Actions builds, scans, pushes `:<sha>` to ECR and runs `campus-deploy <sha>`
on the k3s server through SSM. Repository settings → *Secrets*: `AWS_ACCESS_KEY_ID`,
`AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` (Learner Lab) **or** *Variables*: `AWS_ROLE_ARN`
(own account, OIDC, `terraform output ci_role_arn`). Create a `production` environment.

Operate without SSH: `scripts/ssm-run.sh "kubectl -n campus get pods -o wide"` or
`aws ssm start-session --target <instance-id>`. Runbooks: [docs/runbooks](docs/runbooks).

Run it locally (unchanged from the template): `cp .env.example .env && docker compose --profile mysql up --build`.

## What I learned
* Designing security as layers you can test: SG references + a stateless NACL + Kubernetes NetworkPolicy.
* Why the cheap path costs operational work: a self-hosted DB means I own replication, backups, failover and patching.
* Secrets have a lifecycle (generate → store → deliver → rotate) and leak through state, logs and command lines if you are careless.
* Immutable image tags + readiness-gated rollouts make deploys and rollbacks boring — which is the goal.

Based on the course template [weeebdev-edu/css4005-final-project](https://github.com/weeebdev-edu/css4005-final-project).

<!-- rolling update demo -->
