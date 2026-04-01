output "raw_bucket_arn" {
  description = "ARN of the S3 raw bucket"
  value       = module.s3.raw_bucket_arn
}

output "refine_bucket_arn" {
  description = "ARN of the S3 refine bucket"
  value       = module.s3.refine_bucket_arn
}

output "ecr_repository_urls" {
  description = "ECR repository URLs for each service image"
  value       = module.ecr.repository_urls
}

output "batch_job_queue_arn" {
  description = "ARN of the AWS Batch job queue"
  value       = module.batch.job_queue_arn
}

output "batch_ingestion_job_definition_arn" {
  description = "ARN of the ingestion job definition"
  value       = module.batch.ingestion_job_definition_arn
}

output "batch_processor_job_definition_arn" {
  description = "ARN of the processor job definition"
  value       = module.batch.processor_job_definition_arn
}

output "snowflake_external_stage_name" {
  description = "Snowflake external stage name pointing to S3 refine bucket"
  value       = module.snowflake_stage.stage_name
}
