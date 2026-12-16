# Least-privilege identities. On an own account (lab_mode = false) these roles are
# created. On AWS Academy Learner Lab IAM role creation is blocked, so the
# instances use LabInstanceProfile and the SAME policy documents are exported as
# JSON (terraform output iam_policy_json) for the report: that's the design we
# would attach in a real account (ADR-0005).

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  account = data.aws_caller_identity.current.account_id
  region  = data.aws_region.current.region
  ssm_arn = "arn:${data.aws_partition.current.partition}:ssm:${local.region}:${local.account}:parameter/${var.prefix}"
  log_arn = "arn:${data.aws_partition.current.partition}:logs:${local.region}:${local.account}:log-group:/${var.prefix}/*"
}

# ---------- k3s nodes (server + agents; pods use the node role via IMDSv2) ----------
data "aws_iam_policy_document" "node" {
  statement {
    sid       = "ReadOwnAppSecrets"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = ["${local.ssm_arn}/app/*", "${local.ssm_arn}/k3s/*", "${local.ssm_arn}/monitoring/*", "${local.ssm_arn}/db/app_rw_password"]
  }
  statement {
    sid       = "DecryptSecureStringWithAwsManagedKey"
    actions   = ["kms:Decrypt"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${local.region}.amazonaws.com", "s3.${local.region}.amazonaws.com"]
    }
  }
  statement {
    sid       = "AttachmentsReadWriteOwnPrefix"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${var.bucket_arn}/items/*"]
  }
  statement {
    sid       = "ReadPlatformManifests"
    actions   = ["s3:GetObject"]
    resources = ["${var.bucket_arn}/platform/*"]
  }
  statement {
    sid       = "ListBucketForReadiness"
    actions   = ["s3:ListBucket"]
    resources = [var.bucket_arn]
  }
  statement {
    sid       = "PullOwnImage"
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"]
    resources = [var.ecr_repository_arn]
  }
  statement {
    sid       = "EcrToken"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid       = "ShipLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = [local.log_arn, "${local.log_arn}:*"]
  }
  statement {
    sid       = "Metrics"
    actions   = ["cloudwatch:PutMetricData", "cloudwatch:GetMetricData", "cloudwatch:ListMetrics", "ec2:DescribeTags", "ec2:DescribeInstances"]
    resources = ["*"]
  }
}

# ---------- MySQL VMs ----------
data "aws_iam_policy_document" "db" {
  statement {
    sid       = "ReadDbSecrets"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = ["${local.ssm_arn}/db/*"]
  }
  statement {
    sid       = "DecryptSecureString"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${local.region}.amazonaws.com", "s3.${local.region}.amazonaws.com"]
    }
  }
  statement {
    sid       = "WriteAndReadBackups"
    actions   = ["s3:PutObject", "s3:GetObject"]
    resources = ["${var.bucket_arn}/backups/mysql/*"]
  }
  statement {
    sid       = "ListBackups"
    actions   = ["s3:ListBucket"]
    resources = [var.bucket_arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["backups/mysql/*"]
    }
  }
  statement {
    sid       = "ShipLogsAndMetrics"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams", "cloudwatch:PutMetricData", "ec2:DescribeTags"]
    resources = ["*"]
  }
}

# ---------- GitHub Actions (OIDC) ----------
data "aws_iam_policy_document" "ci" {
  statement {
    sid       = "EcrPushOwnRepo"
    actions   = ["ecr:BatchCheckLayerAvailability", "ecr:CompleteLayerUpload", "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart", "ecr:BatchGetImage", "ecr:DescribeImages", "ecr:DescribeImageScanFindings"]
    resources = [var.ecr_repository_arn]
  }
  statement {
    sid       = "EcrToken"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid       = "UploadReleaseManifests"
    actions   = ["s3:PutObject"]
    resources = ["${var.bucket_arn}/platform/releases/*"]
  }
  statement {
    sid       = "DeployViaSsmRunCommandOnTaggedServerOnly"
    actions   = ["ssm:SendCommand"]
    resources = ["arn:${data.aws_partition.current.partition}:ec2:${local.region}:${local.account}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "ssm:resourceTag/Role"
      values   = ["k3s-server"]
    }
  }
  statement {
    sid       = "RunShellDocument"
    actions   = ["ssm:SendCommand"]
    resources = ["arn:${data.aws_partition.current.partition}:ssm:${local.region}::document/AWS-RunShellScript"]
  }
  statement {
    sid       = "ReadCommandResultAndFindServer"
    actions   = ["ssm:GetCommandInvocation", "ssm:ListCommandInvocations", "ec2:DescribeInstances"]
    resources = ["*"]
  }
  statement {
    sid       = "ReadPlatformParams"
    actions   = ["ssm:GetParameter"]
    resources = ["${local.ssm_arn}/platform/*"]
  }
}

data "aws_iam_policy_document" "ec2_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "dlm_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["dlm.amazonaws.com"]
    }
  }
}

# ---------------- real-account resources (count = 0 on Learner Lab) ----------------
locals {
  create = var.lab_mode ? 0 : 1
  roles  = { node = data.aws_iam_policy_document.node.json, db = data.aws_iam_policy_document.db.json }
}

resource "aws_iam_role" "instance" {
  for_each           = var.lab_mode ? {} : local.roles
  name               = "${var.prefix}-${each.key}-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
}

resource "aws_iam_role_policy" "instance" {
  for_each = var.lab_mode ? {} : local.roles
  name     = "${var.prefix}-${each.key}-least-privilege"
  role     = aws_iam_role.instance[each.key].id
  policy   = each.value
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  for_each   = var.lab_mode ? {} : local.roles
  role       = aws_iam_role.instance[each.key].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "instance" {
  for_each = var.lab_mode ? {} : local.roles
  name     = "${var.prefix}-${each.key}-profile"
  role     = aws_iam_role.instance[each.key].name
}

resource "aws_iam_role" "dlm" {
  count              = local.create
  name               = "${var.prefix}-dlm-role"
  assume_role_policy = data.aws_iam_policy_document.dlm_trust.json
}

resource "aws_iam_role_policy_attachment" "dlm" {
  count      = local.create
  role       = aws_iam_role.dlm[0].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSDataLifecycleManagerServiceRole"
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = var.lab_mode || var.github_repository == "" ? 0 : 1
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "github_trust" {
  count = var.lab_mode || var.github_repository == "" ? 0 : 1
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repository}:ref:refs/heads/main", "repo:${var.github_repository}:environment:production"]
    }
  }
}

resource "aws_iam_role" "ci" {
  count              = var.lab_mode || var.github_repository == "" ? 0 : 1
  name               = "${var.prefix}-github-ci-role"
  assume_role_policy = data.aws_iam_policy_document.github_trust[0].json
}

resource "aws_iam_role_policy" "ci" {
  count  = var.lab_mode || var.github_repository == "" ? 0 : 1
  name   = "${var.prefix}-ci-least-privilege"
  role   = aws_iam_role.ci[0].id
  policy = data.aws_iam_policy_document.ci.json
}

data "aws_iam_role" "lab" {
  count = var.lab_mode ? 1 : 0
  name  = var.lab_role_name
}