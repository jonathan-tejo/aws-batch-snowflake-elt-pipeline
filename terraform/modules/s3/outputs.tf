output "raw_bucket_arn"    { value = aws_s3_bucket.raw.arn }
output "raw_bucket_name"   { value = aws_s3_bucket.raw.id }
output "refine_bucket_arn"  { value = aws_s3_bucket.refine.arn }
output "refine_bucket_name" { value = aws_s3_bucket.refine.id }
