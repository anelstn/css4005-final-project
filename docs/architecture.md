# Architecture — ci-anel-sultanbek-1245 (Campus Job Board on AWS us-east-1)

```mermaid
flowchart TB
  user([Students / employers]) -->|HTTPS 443<br/>HTTP 80 → 301| alb
  gh[GitHub Actions<br/>lint·test·gitleaks·trivy·build] -->|push :sha| ecr[(ECR<br/>ci-anel-sultanbek-1245/campus-jobs<br/>IMMUTABLE, scan on push)]
  gh -->|SSM Run Command<br/>campus-deploy sha| server

  subgraph vpc["VPC ci-anel-sultanbek-1245-vpc · 10.39.0.0/16"]
    direction TB
    subgraph aza["us-east-1a"]
      pubA["public 10.39.0.0/24<br/>ALB node · NAT instance t3.micro"]
      appA["app 10.39.10.0/24<br/>k3s server 10.39.10.10 (Prometheus, Grafana)<br/>k3s agent(s) (ASG)"]
      dbA["db 10.39.20.0/24<br/>MySQL PRIMARY 10.39.20.10<br/>+ data EBS gp3 (encrypted)"]
    end
    subgraph azb["us-east-1b"]
      pubB["public 10.39.1.0/24<br/>ALB node"]
      appB["app 10.39.11.0/24<br/>k3s agent(s) (ASG)"]
      dbB["db 10.39.21.0/24<br/>MySQL REPLICA 10.39.21.10<br/>+ data EBS gp3 (encrypted)"]
    end
    alb{{"ALB ci-anel-sultanbek-1245-alb<br/>self-signed cert in ACM<br/>health /readyz"}}
    server[k3s server]
    alb -->|:80 Traefik ingress<br/>SG ref alb→nodes| appA & appB
    appA & appB -->|3306 SG ref nodes→db| dbA
    dbA -. GTID async replication .-> dbB
    appA & appB & dbA & dbB -->|egress| nat[NAT instance] --> igw[IGW]
    s3ep[S3 gateway endpoint]
  end

  dbA & dbB -->|mysqldump hourly · binlogs every 5 min| s3[(S3 ci-anel-sultanbek-1245-files<br/>items/ · backups/ · platform/<br/>versioning · lifecycle · BPA · SSE-KMS)]
  appA & appB -->|presigned URLs 300 s| s3
  dlm[DLM snapshots every 4 h<br/>retain 14 days] --> dbA & dbB
  ssm[(SSM Parameter Store<br/>SecureString /ci-anel-sultanbek-1245/*)] -->|at boot / deploy<br/>via instance role| appA & dbA & dbB
  appA & appB -->|Fluent Bit · CW agent| cw[CloudWatch<br/>Logs · 8 alarms · dashboard · SNS email]
  dbA & dbB -->|CW agent · lag metric| cw
```

| Tier | us-east-1a | us-east-1b | Route table |
|---|---|---|---|
| public | 10.39.0.0/24 | 10.39.1.0/24 | `rt-public`: 0.0.0.0/0 → IGW |
| app (private) | 10.39.10.0/24 | 10.39.11.0/24 | `rt-private`: 0.0.0.0/0 → NAT ENI, S3 → gateway endpoint |
| db (private) | 10.39.20.0/24 | 10.39.21.0/24 | `rt-private` (same) + NACL `db-nacl` |

Request path: browser → ALB (TLS terminates, `X-Amzn-Trace-Id` added) → node :80 Traefik
→ Service `campus-jobs` → pod :8000 (logs the trace id as `request_id`) → MySQL primary.