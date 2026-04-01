output "batch_execution_role_arn" { value = aws_iam_role.batch_execution.arn }
output "batch_job_role_arn"       { value = aws_iam_role.batch_job.arn }
output "batch_service_role_arn"   { value = aws_iam_role.batch_service.arn }
