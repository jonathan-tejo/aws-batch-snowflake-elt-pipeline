# ─── Compute Environment (Fargate) ───────────────────────────────────────────
# Using Fargate instead of EC2 to eliminate cluster management and
# pay only for actual job execution time.

resource "aws_batch_compute_environment" "main" {
  compute_environment_name = "${var.project_name}-${var.environment}"
  type                     = "MANAGED"
  state                    = "ENABLED"
  service_role             = var.batch_execution_role_arn

  compute_resources {
    type      = "FARGATE"
    max_vcpus = var.max_vcpus

    subnets            = data.aws_subnets.default.ids
    security_group_ids = [aws_security_group.batch_jobs.id]
  }
}

# ─── Job Queue ────────────────────────────────────────────────────────────────

resource "aws_batch_job_queue" "main" {
  name     = "${var.project_name}-${var.environment}-queue"
  state    = "ENABLED"
  priority = 10

  compute_environment_order {
    order               = 1
    compute_environment = aws_batch_compute_environment.main.arn
  }
}

# ─── Job Definitions ─────────────────────────────────────────────────────────

resource "aws_batch_job_definition" "ingestion" {
  name = "${var.project_name}-ingestion-${var.environment}"
  type = "container"

  platform_capabilities = ["FARGATE"]

  container_properties = jsonencode({
    image = "${var.ecr_ingestion_image_uri}:latest"

    fargatePlatformConfiguration = {
      platformVersion = "LATEST"
    }

    resourceRequirements = [
      { type = "VCPU",   value = "1" },
      { type = "MEMORY", value = "2048" }
    ]

    jobRoleArn       = var.batch_job_role_arn
    executionRoleArn = var.batch_execution_role_arn

    environment = [
      { name = "RAW_BUCKET",   value = var.raw_bucket_name },
      { name = "AWS_REGION",   value = var.aws_region },
      { name = "SPRING_PROFILES_ACTIVE", value = "aws" }
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = "/aws/batch/${var.project_name}/ingestion"
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "ingestion"
      }
    }
  })

  retry_strategy {
    attempts = 2

    evaluate_on_exit {
      on_status_reason = "Host EC2*terminated"
      action           = "RETRY"
    }

    evaluate_on_exit {
      on_reason    = "*"
      on_exit_code = "1"
      action       = "FAILED"
    }
  }

  timeout {
    attempt_duration_seconds = 3600
  }
}

resource "aws_batch_job_definition" "processor" {
  name = "${var.project_name}-processor-${var.environment}"
  type = "container"

  platform_capabilities = ["FARGATE"]

  container_properties = jsonencode({
    image = "${var.ecr_processor_image_uri}:latest"

    fargatePlatformConfiguration = {
      platformVersion = "LATEST"
    }

    resourceRequirements = [
      { type = "VCPU",   value = "2" },
      { type = "MEMORY", value = "4096" }
    ]

    jobRoleArn       = var.batch_job_role_arn
    executionRoleArn = var.batch_execution_role_arn

    environment = [
      { name = "RAW_BUCKET",    value = var.raw_bucket_name },
      { name = "REFINE_BUCKET", value = var.refine_bucket_name },
      { name = "AWS_REGION",    value = var.aws_region }
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = "/aws/batch/${var.project_name}/processor"
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "processor"
      }
    }
  })

  retry_strategy {
    attempts = 2

    evaluate_on_exit {
      on_status_reason = "Host EC2*terminated"
      action           = "RETRY"
    }
  }

  timeout {
    attempt_duration_seconds = 7200
  }
}

# ─── CloudWatch Log Groups ────────────────────────────────────────────────────

resource "aws_cloudwatch_log_group" "ingestion" {
  name              = "/aws/batch/${var.project_name}/ingestion"
  retention_in_days = 30
}

resource "aws_cloudwatch_log_group" "processor" {
  name              = "/aws/batch/${var.project_name}/processor"
  retention_in_days = 30
}

# ─── Networking ───────────────────────────────────────────────────────────────

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

resource "aws_security_group" "batch_jobs" {
  name        = "${var.project_name}-batch-jobs-${var.environment}"
  description = "Security group for AWS Batch Fargate jobs"
  vpc_id      = data.aws_vpc.default.id

  # Outbound: allow HTTPS for S3, ECR, CloudWatch
  egress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTPS for AWS services"
  }

  # No inbound rules needed for batch jobs
}
