# One-time: the encrypted, versioned, private S3 bucket that holds Terraform state.
# Run with local state (this tiny state has no secrets), then use backend.hcl.
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

variable "prefix" {
  type    = string
  default = "ci-anel-sultanbek-1245"
}
variable "region" {
  type    = string
  default = "us-east-1"
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = var.prefix, ManagedBy = "terraform", Course = "CSS4005" }
  }
}

# Created with the AWS CLI: the Learner Lab SCP denies the Object Lock read that
# the aws_s3_bucket resource always performs (see ../modules/bucket).
module "state_bucket" {
  source  = "../modules/bucket"
  name    = "${var.prefix}-tfstate"
  region  = var.region
  project = var.prefix
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = module.state_bucket.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = module.state_bucket.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = module.state_bucket.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "state_tls" {
  bucket     = module.state_bucket.id
  depends_on = [aws_s3_bucket_public_access_block.state]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [module.state_bucket.arn, "${module.state_bucket.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

output "state_bucket" { value = module.state_bucket.bucket }