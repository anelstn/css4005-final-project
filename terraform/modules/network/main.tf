# 3 tiers x 2 AZs carved from the variant CIDR (10.39.0.0/16):
#   public 10.39.0.0/24, 10.39.1.0/24   -> ALB, NAT
#   app    10.39.10.0/24, 10.39.11.0/24 -> k3s nodes (= 10.39.10.0/23)
#   db     10.39.20.0/24, 10.39.21.0/24 -> MySQL primary / replica (= 10.39.20.0/23)
locals {
  public_cidrs = [for i, _ in var.azs : cidrsubnet(var.vpc_cidr, 8, i)]
  app_cidrs    = [for i, _ in var.azs : cidrsubnet(var.vpc_cidr, 8, 10 + i)]
  db_cidrs     = [for i, _ in var.azs : cidrsubnet(var.vpc_cidr, 8, 20 + i)]
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.prefix}-vpc" }
}

# The default SG of the VPC must not allow anything (CIS 5.4)
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.prefix}-default-deny" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.prefix}-igw" }
}

resource "aws_subnet" "public" {
  count             = length(var.azs)
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.public_cidrs[count.index]
  availability_zone = var.azs[count.index]
  # no auto public IPs: only the NAT instance gets one, explicitly
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.prefix}-public-${var.azs[count.index]}", Tier = "public" }
}

resource "aws_subnet" "app" {
  count             = length(var.azs)
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.app_cidrs[count.index]
  availability_zone = var.azs[count.index]
  tags              = { Name = "${var.prefix}-app-${var.azs[count.index]}", Tier = "app" }
}

resource "aws_subnet" "db" {
  count             = length(var.azs)
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.db_cidrs[count.index]
  availability_zone = var.azs[count.index]
  tags              = { Name = "${var.prefix}-db-${var.azs[count.index]}", Tier = "db" }
}

# ---------- public route table ----------
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
  tags = { Name = "${var.prefix}-rt-public" }
}

resource "aws_route_table_association" "public" {
  count          = length(var.azs)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ---------- one NAT for both zones (ADR-0002) ----------
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

resource "aws_security_group" "nat" {
  count       = var.nat_mode == "instance" ? 1 : 0
  name        = "${var.prefix}-nat-sg"
  description = "NAT instance: forwards egress of the private app and db subnets"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "egress traffic from the private app/db subnets only"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = concat(local.app_cidrs, local.db_cidrs)
  }
  egress {
    description = "to the internet (package mirrors, AWS APIs, ECR, k3s install)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${var.prefix}-nat-sg" }
}

resource "aws_instance" "nat" {
  count                       = var.nat_mode == "instance" ? 1 : 0
  ami                         = data.aws_ami.al2023.id
  instance_type               = "t3.micro" # t3.nano ran out of memory
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.nat[0].id]
  associate_public_ip_address = true
  source_dest_check           = false
  user_data_replace_on_change = true
  user_data                   = file("${path.module}/nat-userdata.sh")

  metadata_options {
    http_tokens = "required"
  }
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
  }
  tags = { Name = "${var.prefix}-nat" }
}

resource "aws_eip" "natgw" {
  count  = var.nat_mode == "gateway" ? 1 : 0
  domain = "vpc"
  tags   = { Name = "${var.prefix}-natgw-eip" }
}

resource "aws_nat_gateway" "this" {
  count         = var.nat_mode == "gateway" ? 1 : 0
  allocation_id = aws_eip.natgw[0].id
  subnet_id     = aws_subnet.public[0].id
  tags          = { Name = "${var.prefix}-natgw" }
}

# ---------- private route table (app + db, both zones) ----------
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.prefix}-rt-private" }
}

resource "aws_route" "private_default" {
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  network_interface_id   = var.nat_mode == "instance" ? aws_instance.nat[0].primary_network_interface_id : null
  nat_gateway_id         = var.nat_mode == "gateway" ? aws_nat_gateway.this[0].id : null
}

resource "aws_route_table_association" "app" {
  count          = length(var.azs)
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "db" {
  count          = length(var.azs)
  subnet_id      = aws_subnet.db[count.index].id
  route_table_id = aws_route_table.private.id
}

# Free S3 gateway endpoint: backups, ECR layers and attachments bypass the NAT
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]
  tags              = { Name = "${var.prefix}-vpce-s3" }
}

data "aws_region" "current" {}