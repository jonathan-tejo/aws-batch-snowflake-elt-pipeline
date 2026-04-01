output "job_queue_arn"                    { value = aws_batch_job_queue.main.arn }
output "ingestion_job_definition_arn"     { value = aws_batch_job_definition.ingestion.arn }
output "processor_job_definition_arn"     { value = aws_batch_job_definition.processor.arn }
output "compute_environment_arn"          { value = aws_batch_compute_environment.main.arn }
