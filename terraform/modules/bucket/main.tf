# S3 bucket created with the AWS CLI instead of the aws_s3_bucket resource.
# Why: the AWS provider's aws_s3_bucket always reads the bucket's Object Lock
# configuration, and the AWS Academy Learner Lab SCP explicitly denies
# s3:GetBucketObjectLockConfiguration -> every apply would fail with 403.
# Everything else about the bucket (versioning, encryption, public access block,
# policy, lifecycle) stays in normal Terraform resources in the calling module.
# local-exec runs in Windows PowerShell on the operator's machine.

terraform {
  required_providers {
    aws = { source = "hashicorp/aws" }
  }
}

variable "name" { type = string }
variable "region" { type = string }
variable "project" { type = string }

resource "terraform_data" "bucket" {
  input = { name = var.name, region = var.region, project = var.project }

  provisioner "local-exec" {
    interpreter = ["PowerShell", "-NoProfile", "-Command"]
    command     = <<-PS
      $b = '${self.input.name}'
      aws s3api head-bucket --bucket $b 2>$null
      if ($LASTEXITCODE -ne 0) {
        aws s3api create-bucket --bucket $b --region ${self.input.region} | Out-Null
        if ($LASTEXITCODE -ne 0) { exit 1 }
        aws s3api wait bucket-exists --bucket $b
      }
      aws s3api put-bucket-tagging --bucket $b --tagging 'TagSet=[{Key=Project,Value=${self.input.project}},{Key=Name,Value=${self.input.name}}]'
      exit $LASTEXITCODE
    PS
  }

  # terraform destroy: empty every object version + delete marker, then the bucket
  provisioner "local-exec" {
    when        = destroy
    interpreter = ["PowerShell", "-NoProfile", "-Command"]
    command     = <<-PS
      $b = '${self.input.name}'
      aws s3api head-bucket --bucket $b 2>$null
      if ($LASTEXITCODE -ne 0) { exit 0 }
      $f = Join-Path $env:TEMP "s3-delete-$b.json"
      do {
        $v = aws s3api list-object-versions --bucket $b --max-items 500 --output json | ConvertFrom-Json
        $objs = @(@($v.Versions) + @($v.DeleteMarkers) | Where-Object { $_ } | ForEach-Object { @{ Key = $_.Key; VersionId = $_.VersionId } })
        if ($objs.Count -gt 0) {
          @{ Objects = $objs; Quiet = $true } | ConvertTo-Json -Depth 4 -Compress | Set-Content -Encoding ascii $f
          aws s3api delete-objects --bucket $b --delete "file://$f" | Out-Null
        }
      } while ($objs.Count -gt 0)
      aws s3api delete-bucket --bucket $b
      exit $LASTEXITCODE
    PS
  }
}

data "aws_partition" "this" {}

output "id" {
  value      = var.name
  depends_on = [terraform_data.bucket]
}
output "bucket" {
  value      = var.name
  depends_on = [terraform_data.bucket]
}
output "arn" {
  value      = "arn:${data.aws_partition.this.partition}:s3:::${var.name}"
  depends_on = [terraform_data.bucket]
}