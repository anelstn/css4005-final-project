# ADR-0001: k3s on autoscaled VMs, ALB -> Traefik ingress

**Status:** accepted · **Variant:** `cluster = k3s-on-autoscaled-vms`

## Context
The app tier must run on Kubernetes across 2 AZs inside a $25/month budget. EKS costs
$0.10/h (~$73/month) for the control plane alone. The variant requires k3s with agents in
an ASG/MIG that join at boot with a token from the secret store.

## Decision
* One k3s **server** (control plane + monitoring add-ons) in `app-us-east-1a`, fixed IP
  `10.39.10.10`, built from launch template `ci-anel-sultanbek-1245-k3s-server-lt`.
* k3s **agents** in ASG `ci-anel-sultanbek-1245-k3s-agents-asg` (min 2 / max 4, both app
  subnets) from `...-k3s-agent-lt`. User data reads `/ci-anel-sultanbek-1245/k3s/token`
  from SSM with the instance role and joins; the node gets `topology.kubernetes.io/zone`.
* Ingress path: **ALB :443 → instance target group :80 → Traefik (k3s built-in, servicelb
  hostPort) → Service → pods**. App pods are pinned to `campus/role=worker` nodes.

## Alternatives considered
* **EKS** – managed control plane, HA etcd, IRSA; rejected on cost (control plane alone ≈ 3× budget).
* **k3s fixed 3 nodes** – simpler but no node-level autoscaling; not my variant.
* **AWS Load Balancer Controller (IP targets)** – needs IAM role creation (blocked in Learner Lab).

## Consequences
* (+) ~$0 for the control plane; node scaling by ASG target tracking; CI deploys via SSM.
* (−) Single control-plane node: if `us-east-1a` fails, running pods keep serving (agents and
  Traefik keep working) but the API is unavailable until the server is recreated by
  `terraform apply`. HA would need 3 servers with embedded etcd (≈ +$30/month).
* (−) Terminated agents stay as `NotReady` nodes until `campus-node-gc` (every 5 min) removes them.