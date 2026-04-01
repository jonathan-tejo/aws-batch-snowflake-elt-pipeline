terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    snowflake = {
      source  = "Snowflake-Labs/snowflake"
      version = "~> 0.87"
    }
  }

  # Uncomment for remote state in production
  # backend "s3" {
  #   bucket         = "your-terraform-state-bucket"
  #   key            = "ecommerce-elt/prod/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "terraform-lock"
  #   encrypt        = true
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = merge(var.tags, {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
    })
  }
}

provider "snowflake" {
  account  = var.snowflake_account
  username = var.snowflake_username
  password = var.snowflake_password
  role     = var.snowflake_role
}

# ─── Modules ─────────────────────────────────────────────────────────────────

module "iam" {
  source = "./modules/iam"

  project_name       = var.project_name
  environment        = var.environment
  raw_bucket_name    = var.raw_bucket_name
  refine_bucket_name = var.refine_bucket_name
  aws_account_id     = var.aws_account_id
  aws_region         = var.aws_region
}

module "s3" {
  source = "./modules/s3"

  project_name       = var.project_name
  environment        = var.environment
  raw_bucket_name    = var.raw_bucket_name
  refine_bucket_name = var.refine_bucket_name

  # Allow Snowflake storage integration to read from S3
  snowflake_integration_iam_arn = module.snowflake_stage.storage_integration_iam_user_arn
  snowflake_external_id         = module.snowflake_stage.storage_integration_external_id

  depends_on = [module.snowflake_stage]
}

module "ecr" {
  source = "./modules/ecr"

  project_name = var.project_name
  environment  = var.environment
  repositories = ["ecommerce-ingestion", "ecommerce-processor"]
}

module "batch" {
  source = "./modules/batch"

  project_name            = var.project_name
  environment             = var.environment
  aws_region              = var.aws_region
  batch_execution_role_arn = module.iam.batch_execution_role_arn
  batch_job_role_arn      = module.iam.batch_job_role_arn
  max_vcpus               = var.batch_compute_max_vcpus
  ecr_ingestion_image_uri = module.ecr.repository_urls["ecommerce-ingestion"]
  ecr_processor_image_uri = module.ecr.repository_urls["ecommerce-processor"]
  raw_bucket_name         = var.raw_bucket_name
  refine_bucket_name      = var.refine_bucket_name
}

module "snowflake_stage" {
  source = "./modules/snowflake_stage"

  project_name       = var.project_name
  aws_account_id     = var.aws_account_id
  aws_region         = var.aws_region
  refine_bucket_name = var.refine_bucket_name
}
