# ADR-0002: one NAT for both zones, a NAT instance instead of a NAT Gateway

**Status:** accepted · **Variant:** `monthly_budget_usd = 25`

## Context
Private app and db subnets need egress (apt, k3s install, ECR, SSM). A NAT Gateway costs
$0.045/h + $0.045/GB ≈ $33/month per AZ: one gateway is already above the $25 budget.

## Decision
`nat_mode = "instance"`: one `t3.micro` Amazon Linux NAT instance (t3.nano: the first boot ran out of memory) (`ci-anel-sultanbek-1245-nat`,
≈ $3.8/month) in `public-us-east-1a`, source/dest check off, iptables MASQUERADE, automatic
security updates. One private route table for both zones. Plus a **free S3 gateway endpoint**
so backups, ECR layers and attachments never cross the NAT. `nat_mode = "gateway"` switches
to a managed NAT Gateway with one variable.

## Alternatives
* NAT Gateway per AZ (HA, ~$66/month), single NAT Gateway (~$33/month), no NAT (public IPs on
  every node: violates the private-tier requirement).

## Consequences
* (+) Fits the budget; egress keeps working for both zones.
* (−) The NAT is a single point of failure for **egress only**: if `us-east-1a` or the instance
  fails, running pods and the DB keep serving (inbound goes through the ALB), but new image pulls,
  patches and SSM sessions in private subnets stop until the NAT is recreated (`terraform apply`).