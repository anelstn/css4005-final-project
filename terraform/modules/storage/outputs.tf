output "bucket_name" { value = aws_s3_bucket.files.bucket }
output "bucket_arn" { value = aws_s3_bucket.files.arn }
output "logs_bucket_name" { value = aws_s3_bucket.logs.bucket }
output "logs_bucket_arn" { value = aws_s3_bucket.logs.arn }