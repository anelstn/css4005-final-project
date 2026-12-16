variable "prefix" { type = string }

resource "aws_ecr_repository" "app" {
  name                 = "${var.prefix}/campus-jobs"
  image_tag_mutability = "IMMUTABLE" # a git SHA tag can never be overwritten
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
  encryption_configuration {
    encryption_type = "AES256"
  }
}

resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "keep the last 20 images (rollback window), stay inside the free 500 MB"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 20 }
      action       = { type = "expire" }
    }]
  })
}

output "repository_url" { value = aws_ecr_repository.app.repository_url }
output "repository_arn" { value = aws_ecr_repository.app.arn }
output "repository_name" { value = aws_ecr_repository.app.name }