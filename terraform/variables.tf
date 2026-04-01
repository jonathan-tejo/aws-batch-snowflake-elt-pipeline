variable "project_name" {
  description = "Project identifier used as prefix for all resources"
  type        = string
  default     = "ecommerce-elt"
}

variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "aws_account_id" {
  description = "AWS account ID"
  type        = string
}

variable "environment" {
  description = "Deployment environment (dev, staging, prod)"
  type        = string
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be dev, staging, or prod."
  }
}

variable "raw_bucket_name" {
  description = "S3 bucket name for raw (landing) data"
  type        = string
}

variable "refine_bucket_name" {
  description = "S3 bucket name for refined (processed) data"
  type        = string
}

variable "batch_compute_max_vcpus" {
  description = "Maximum vCPUs for AWS Batch compute environment"
  type        = number
  default     = 16
}

variable "batch_fargate_platform_version" {
  description = "Fargate platform version for AWS Batch"
  type        = string
  default     = "LATEST"
}

variable "snowflake_account" {
  description = "Snowflake account identifier (e.g. abc12345.us-east-1)"
  type        = string
}

variable "snowflake_username" {
  description = "Snowflake service user for Terraform"
  type        = string
}

variable "snowflake_password" {
  description = "Snowflake service user password"
  type        = string
  sensitive   = true
}

variable "snowflake_role" {
  description = "Snowflake role with SYSADMIN or equivalent privileges"
  type        = string
  default     = "SYSADMIN"
}

variable "snowflake_warehouse" {
  description = "Snowflake warehouse for Terraform operations"
  type        = string
  default     = "TRANSFORMING_WH"
}

variable "tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default     = {}
}
