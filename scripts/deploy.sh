#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# deploy.sh — Full infrastructure and image deployment
# Run once to bootstrap, then use for updates.
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

ENV="${ENV:-prod}"
AWS_REGION="${AWS_REGION:-us-east-1}"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

log() { echo "[$(date -u +%H:%M:%S)] $*"; }

log "=== Deploying aws-batch-snowflake-elt-pipeline (env=${ENV}) ==="

# ─── 1. Terraform ─────────────────────────────────────────────────────────────
log "--- Terraform apply"
cd "${REPO_ROOT}/terraform/environments/${ENV}"
terraform init -upgrade
terraform apply -var-file=terraform.tfvars -auto-approve
AWS_ACCOUNT_ID=$(terraform output -raw aws_account_id 2>/dev/null || \
    aws sts get-caller-identity --query Account --output text)

# ─── 2. ECR login ─────────────────────────────────────────────────────────────
log "--- ECR login"
aws ecr get-login-password --region "${AWS_REGION}" | \
    docker login --username AWS --password-stdin \
    "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

# ─── 3. Build and push Spring Batch image ─────────────────────────────────────
log "--- Building ingestion image"
cd "${REPO_ROOT}/spring-batch-app"
docker build -t ecommerce-ingestion:latest .
docker tag ecommerce-ingestion:latest \
    "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/ecommerce-elt-ecommerce-ingestion:latest"
docker push \
    "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/ecommerce-elt-ecommerce-ingestion:latest"
log "Ingestion image pushed"

# ─── 4. Build and push processor image ───────────────────────────────────────
log "--- Building processor image"
cd "${REPO_ROOT}/batch-processor"
docker build -t ecommerce-processor:latest .
docker tag ecommerce-processor:latest \
    "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/ecommerce-elt-ecommerce-processor:latest"
docker push \
    "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/ecommerce-elt-ecommerce-processor:latest"
log "Processor image pushed"

# ─── 5. Snowflake DDL ─────────────────────────────────────────────────────────
log "--- Running Snowflake DDL setup"
snowsql -a "${SNOWFLAKE_ACCOUNT}" \
        -u "${SNOWFLAKE_USER}" \
        -f "${REPO_ROOT}/scripts/setup_snowflake.sql" \
        --option exit_on_error=true
log "Snowflake setup complete"

log "=== Deployment complete ==="
log "Run the pipeline with: ./scripts/run_pipeline.sh --date $(date -u +%Y-%m-%d)"
