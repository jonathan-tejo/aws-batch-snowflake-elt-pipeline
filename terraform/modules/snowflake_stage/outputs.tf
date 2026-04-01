output "stage_name" {
  value = snowflake_stage.s3_refine.name
}

output "storage_integration_iam_user_arn" {
  description = "IAM User ARN that Snowflake uses to access S3. Add to S3 bucket policy."
  value       = snowflake_storage_integration.s3_refine.storage_aws_iam_user_arn
}

output "storage_integration_external_id" {
  description = "External ID for the S3 bucket policy condition."
  value       = snowflake_storage_integration.s3_refine.storage_aws_external_id
}

output "raw_database_name"      { value = snowflake_database.raw.name }
output "analytics_database_name" { value = snowflake_database.analytics.name }
