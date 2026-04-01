# ─── Snowflake Storage Integration ───────────────────────────────────────────
# Creates a trust relationship between Snowflake and AWS.
# After apply, you must run: ALTER INTEGRATION <name> REFRESH;
# and capture the IAM user ARN + external ID for the S3 bucket policy.

resource "snowflake_storage_integration" "s3_refine" {
  name    = "${upper(replace(var.project_name, "-", "_"))}_S3_INTEGRATION"
  comment = "Integration for reading Parquet files from S3 refine bucket"
  type    = "EXTERNAL_STAGE"
  enabled = true

  storage_provider     = "S3"
  storage_aws_role_arn = "arn:aws:iam::${var.aws_account_id}:role/${var.project_name}-snowflake-integration"

  storage_allowed_locations = [
    "s3://${var.refine_bucket_name}/"
  ]
}

# ─── Snowflake Databases ──────────────────────────────────────────────────────

resource "snowflake_database" "raw" {
  name    = "${upper(replace(var.project_name, "-", "_"))}_RAW_DB"
  comment = "Landing zone for data loaded from S3 refine bucket"
}

resource "snowflake_database" "analytics" {
  name    = "${upper(replace(var.project_name, "-", "_"))}_ANALYTICS_DB"
  comment = "Transformed data: dbt staging, intermediate, and mart models"
}

# ─── Schemas ─────────────────────────────────────────────────────────────────

resource "snowflake_schema" "raw_ecommerce" {
  database = snowflake_database.raw.name
  name     = "ECOMMERCE"
  comment  = "Raw e-commerce tables loaded from S3"
}

resource "snowflake_schema" "analytics_staging" {
  database = snowflake_database.analytics.name
  name     = "STAGING"
}

resource "snowflake_schema" "analytics_intermediate" {
  database = snowflake_database.analytics.name
  name     = "INTERMEDIATE"
}

resource "snowflake_schema" "analytics_marts" {
  database = snowflake_database.analytics.name
  name     = "MARTS"
}

# ─── External Stage ───────────────────────────────────────────────────────────

resource "snowflake_stage" "s3_refine" {
  name        = "S3_REFINE_STAGE"
  database    = snowflake_database.raw.name
  schema      = snowflake_schema.raw_ecommerce.name
  url         = "s3://${var.refine_bucket_name}/"
  storage_integration = snowflake_storage_integration.s3_refine.name
  comment     = "External stage pointing to S3 refine bucket"

  file_format = "TYPE = PARQUET"
}

# ─── Warehouses ───────────────────────────────────────────────────────────────

resource "snowflake_warehouse" "loading" {
  name           = "LOADING_WH"
  warehouse_size = "X-SMALL"
  auto_suspend   = 60
  auto_resume    = true
  comment        = "Used for COPY INTO operations from S3"
}

resource "snowflake_warehouse" "transforming" {
  name           = "TRANSFORMING_WH"
  warehouse_size = "X-SMALL"
  auto_suspend   = 60
  auto_resume    = true
  comment        = "Used by dbt for transformation workloads"
}
