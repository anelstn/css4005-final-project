# Runbook: build the platform from zero (AWS)

Prereqs on your PC: Terraform ≥ 1.10, AWS CLI v2, Session Manager plugin, Git Bash, Docker.
Learner Lab: *Start Lab* → *AWS Details* → copy the CLI credentials into `~/.aws/credentials`.

```bash
# 1. state bucket (once)
terraform -chdir=terraform/bootstrap init && terraform -chdir=terraform/bootstrap apply
cp terraform/backend.hcl.example terraform/backend.hcl
# 2. platform (time it for the report)
cd terraform
terraform init -backend-config=backend.hcl
time terraform apply -var alert_email=you@example.com
# 3. first deploy: push to main (GitHub Actions) — or manually:
#    build + push the image, upload k8s/app to s3://<bucket>/platform/releases/<sha>/k8s/,
#    scripts/ssm-run.sh "campus-deploy <sha>"
# 4. open the app
terraform output app_url           # browser warning = self-signed cert (ADR-0004)
```
Access without SSH: `aws ssm start-session --target <instance-id>`.
Grafana: `aws ssm start-session --target <server-id> --document-name AWS-StartPortForwardingSession --parameters portNumber=3000,localPortNumber=3000`
after `kubectl -n monitoring port-forward svc/grafana 3000:3000` on the server (or
`scripts/ssm-run.sh` + NodePort-free port-forward). Admin password: SSM `/…/monitoring/grafana_admin_password`.

Teardown: `terraform destroy` (then `terraform -chdir=bootstrap destroy` after grading) and
screenshot the empty EC2/VPC/S3 consoles + `aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=ci-anel-sultanbek-1245`.