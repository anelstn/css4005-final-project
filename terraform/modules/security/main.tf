# Layer 1: stateful security groups chained by SG reference.
#   internet --80/443--> ALB SG --80--> nodes SG --3306--> db SG
# Layer 2: stateless NACL on the db subnets (deny by default, explicit allows).

resource "aws_security_group" "alb" {
  name        = "${var.prefix}-alb-sg"
  description = "ALB: the only internet-facing entry point (80/443)"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.prefix}-alb-sg" }
}

resource "aws_security_group" "nodes" {
  name        = "${var.prefix}-k3s-nodes-sg"
  description = "k3s server and agents (app tier)"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.prefix}-k3s-nodes-sg" }
}

resource "aws_security_group" "db" {
  name        = "${var.prefix}-db-sg"
  description = "Self-hosted MySQL primary and replica (db tier)"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.prefix}-db-sg" }
}

# ---------------- ALB ----------------
resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from the internet"
  cidr_ipv4         = "0.0.0.0/0" #trivy:ignore:AVD-AWS-0107 public web entry point by design
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from the internet (redirected to HTTPS)"
  cidr_ipv4         = "0.0.0.0/0" #trivy:ignore:AVD-AWS-0107 redirect-only listener
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_nodes" {
  security_group_id            = aws_security_group.alb.id
  description                  = "to the Traefik ingress on the k3s nodes"
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

# ---------------- k3s nodes ----------------
resource "aws_vpc_security_group_ingress_rule" "nodes_from_alb" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "HTTP from the ALB only (Traefik ingress)"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_vpc_security_group_ingress_rule" "nodes_api" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "k3s API (agents join the server)"
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = "tcp"
  from_port                    = 6443
  to_port                      = 6443
}

resource "aws_vpc_security_group_ingress_rule" "nodes_flannel" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "flannel VXLAN pod network between nodes"
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = "udp"
  from_port                    = 8472
  to_port                      = 8472
}

resource "aws_vpc_security_group_ingress_rule" "nodes_kubelet" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "kubelet API / metrics-server between nodes"
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = "tcp"
  from_port                    = 10250
  to_port                      = 10250
}

resource "aws_vpc_security_group_ingress_rule" "nodes_traefik_internal" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "ingress traffic forwarded between nodes (servicelb)"
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_vpc_security_group_egress_rule" "nodes_all" {
  security_group_id = aws_security_group.nodes.id
  description       = "egress via NAT / S3 endpoint (images, AWS APIs, MySQL)"
  cidr_ipv4         = "0.0.0.0/0" #trivy:ignore:AVD-AWS-0104 egress only, private subnet behind NAT
  ip_protocol       = "-1"
}

# ---------------- database ----------------
resource "aws_vpc_security_group_ingress_rule" "db_from_nodes" {
  security_group_id            = aws_security_group.db.id
  description                  = "MySQL from the app tier only"
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

resource "aws_vpc_security_group_ingress_rule" "db_replication" {
  security_group_id            = aws_security_group.db.id
  description                  = "MySQL replication between primary and replica"
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

resource "aws_vpc_security_group_egress_rule" "db_all" {
  security_group_id = aws_security_group.db.id
  description       = "egress via NAT / S3 endpoint (patches, SSM, backups to S3)"
  cidr_ipv4         = "0.0.0.0/0" #trivy:ignore:AVD-AWS-0104 egress only, private subnet behind NAT
  ip_protocol       = "-1"
}

# ---------------- second layer: NACL on db subnets ----------------
resource "aws_network_acl" "db" {
  vpc_id     = var.vpc_id
  subnet_ids = var.db_subnet_ids
  tags       = { Name = "${var.prefix}-db-nacl" }
}

locals {
  # rule numbers: 100+ app tier, 200+ db tier, 300 explicit public deny, 400 return traffic
  db_in_rules = concat(
    [for i, c in var.public_cidrs : { n = 90 + i, action = "deny", cidr = c, from = 0, to = 65535, proto = "-1" }],
    [for i, c in var.app_cidrs : { n = 100 + i, action = "allow", cidr = c, from = 3306, to = 3306, proto = "tcp" }],
    [for i, c in var.db_cidrs : { n = 200 + i, action = "allow", cidr = c, from = 3306, to = 3306, proto = "tcp" }],
    # stateless: replies to the instances' own outbound connections (NAT, S3, SSM, replication)
    [{ n = 400, action = "allow", cidr = "0.0.0.0/0", from = 1024, to = 65535, proto = "tcp" }],
    [{ n = 410, action = "allow", cidr = "0.0.0.0/0", from = 1024, to = 65535, proto = "udp" }],
  )
  db_out_rules = concat(
    [for i, c in var.app_cidrs : { n = 100 + i, action = "allow", cidr = c, from = 1024, to = 65535, proto = "tcp" }],
    [for i, c in var.db_cidrs : { n = 200 + i, action = "allow", cidr = c, from = 0, to = 65535, proto = "tcp" }],
    [{ n = 300, action = "allow", cidr = "0.0.0.0/0", from = 443, to = 443, proto = "tcp" }],
    [{ n = 310, action = "allow", cidr = "0.0.0.0/0", from = 80, to = 80, proto = "tcp" }],
    [{ n = 320, action = "allow", cidr = "0.0.0.0/0", from = 53, to = 53, proto = "udp" }],
    [{ n = 330, action = "allow", cidr = "0.0.0.0/0", from = 123, to = 123, proto = "udp" }],
  )
}

resource "aws_network_acl_rule" "db_in" {
  for_each       = { for r in local.db_in_rules : tostring(r.n) => r }
  network_acl_id = aws_network_acl.db.id
  egress         = false
  rule_number    = each.value.n
  rule_action    = each.value.action
  protocol       = each.value.proto
  cidr_block     = each.value.cidr
  from_port      = each.value.proto == "-1" ? null : each.value.from
  to_port        = each.value.proto == "-1" ? null : each.value.to
}

resource "aws_network_acl_rule" "db_out" {
  for_each       = { for r in local.db_out_rules : tostring(r.n) => r }
  network_acl_id = aws_network_acl.db.id
  egress         = true
  rule_number    = each.value.n
  rule_action    = each.value.action
  protocol       = each.value.proto
  cidr_block     = each.value.cidr
  from_port      = each.value.from
  to_port        = each.value.to
}
