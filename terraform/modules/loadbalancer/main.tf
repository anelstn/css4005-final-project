variable "prefix" { type = string }
variable "vpc_id" { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "alb_sg_id" { type = string }
variable "logs_bucket" { type = string }
variable "domain_name" {
  type    = string
  default = ""
}

# ALB in both public subnets (2 AZs) -> Traefik ingress (port 80) on the k3s agents.
resource "aws_lb" "this" {
  name                       = substr("${var.prefix}-alb", 0, 32)
  load_balancer_type         = "application"
  internal                   = false #trivy:ignore:AVD-AWS-0053 public web entry point
  security_groups            = [var.alb_sg_id]
  subnets                    = var.public_subnet_ids
  drop_invalid_header_fields = true
  idle_timeout               = 60

  access_logs {
    bucket  = var.logs_bucket
    prefix  = "alb"
    enabled = true
  }
  tags = { Name = "${var.prefix}-alb" }
}

resource "aws_lb_target_group" "ingress" {
  name                 = substr("${var.prefix}-ingress-tg", 0, 32)
  port                 = 80
  protocol             = "HTTP"
  vpc_id               = var.vpc_id
  target_type          = "instance"
  deregistration_delay = 30

  health_check {
    path                = "/readyz" # the app's readiness, through Traefik and the Service
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
  tags = { Name = "${var.prefix}-ingress-tg" }
}

# ---------- TLS: self-signed cert imported into ACM (no domain; ADR-0004) ----------
resource "tls_private_key" "alb" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "alb" {
  private_key_pem = tls_private_key.alb.private_key_pem
  subject {
    common_name  = aws_lb.this.dns_name
    organization = var.prefix
  }
  dns_names             = [aws_lb.this.dns_name]
  validity_period_hours = 24 * 90
  allowed_uses          = ["key_encipherment", "digital_signature", "server_auth"]
}

resource "aws_acm_certificate" "alb" {
  private_key      = tls_private_key.alb.private_key_pem
  certificate_body = tls_self_signed_cert.alb.cert_pem
  tags             = { Name = "${var.prefix}-alb-selfsigned" }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.alb.arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.ingress.arn
  }
}

resource "aws_lb_listener" "http_redirect" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      protocol    = "HTTPS"
      port        = "443"
      status_code = "HTTP_301"
    }
  }
}

output "alb_dns_name" { value = aws_lb.this.dns_name }
output "alb_arn_suffix" { value = aws_lb.this.arn_suffix }
output "target_group_arn" { value = aws_lb_target_group.ingress.arn }
output "target_group_arn_suffix" { value = aws_lb_target_group.ingress.arn_suffix }