#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# run_pipeline.sh — Manual pipeline trigger
#
# Usage:
#   ./scripts/run_pipeline.sh --date 2024-01-15
#   ./scripts/run_pipeline.sh --stage ingest  --date 2024-01-15
#   ./scripts/run_pipeline.sh --stage process --date 2024-01-15
#   ./scripts/run_pipeline.sh --stage transform
#
# Prerequisites: AWS CLI configured, JOB_QUEUE and JOB_DEFs set in environment
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

STAGE="all"
PROCESS_DATE=$(date -u +%Y-%m-%d)

# ─── Parse arguments ──────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
    case $1 in
        --stage)  STAGE="$2";        shift 2 ;;
        --date)   PROCESS_DATE="$2"; shift 2 ;;
        *)        echo "Unknown arg: $1"; exit 1 ;;
    esac
done

# ─── Config from environment (set by bootstrap.sh or CI) ─────────────────────
AWS_REGION="${AWS_REGION:-us-east-1}"
JOB_QUEUE="${JOB_QUEUE:-$(aws batch describe-job-queues \
    --query 'jobQueues[0].jobQueueArn' --output text --region "${AWS_REGION}")}"
INGESTION_JOB_DEF="${INGESTION_JOB_DEF:-ecommerce-elt-ingestion-prod}"
PROCESSOR_JOB_DEF="${PROCESSOR_JOB_DEF:-ecommerce-elt-processor-prod}"
DBT_PROFILE="${DBT_PROFILE:-prod}"

log() { echo "[$(date -u +%H:%M:%S)] $*"; }

wait_for_batch_job() {
    local job_id="$1"
    local job_name="$2"
    log "Waiting for AWS Batch job: ${job_name} (${job_id})"

    while true; do
        STATUS=$(aws batch describe-jobs \
            --jobs "${job_id}" \
            --query 'jobs[0].status' \
            --output text \
            --region "${AWS_REGION}")

        case "${STATUS}" in
            SUCCEEDED) log "Job ${job_name} SUCCEEDED"; return 0 ;;
            FAILED)    log "Job ${job_name} FAILED";    return 1 ;;
            *)         log "Job ${job_name} status: ${STATUS} — waiting..."; sleep 30 ;;
        esac
    done
}

# ─── Stage: Ingest ────────────────────────────────────────────────────────────
run_ingest() {
    log "Submitting ingestion job for date=${PROCESS_DATE}"

    for ENTITY in orders customers products; do
        JOB_ID=$(aws batch submit-job \
            --job-name  "ingest-${ENTITY}-${PROCESS_DATE}" \
            --job-queue "${JOB_QUEUE}" \
            --job-definition "${INGESTION_JOB_DEF}" \
            --container-overrides "{
                \"environment\": [
                    {\"name\": \"ENTITY\",        \"value\": \"${ENTITY}\"},
                    {\"name\": \"PROCESS_DATE\",  \"value\": \"${PROCESS_DATE}\"}
                ]
            }" \
            --query 'jobId' \
            --output text \
            --region "${AWS_REGION}")

        wait_for_batch_job "${JOB_ID}" "ingest-${ENTITY}"
    done
}

# ─── Stage: Process ───────────────────────────────────────────────────────────
run_process() {
    log "Submitting processor jobs for date=${PROCESS_DATE}"

    for ENTITY in orders customers products; do
        JOB_ID=$(aws batch submit-job \
            --job-name  "process-${ENTITY}-${PROCESS_DATE}" \
            --job-queue "${JOB_QUEUE}" \
            --job-definition "${PROCESSOR_JOB_DEF}" \
            --container-overrides "{
                \"environment\": [
                    {\"name\": \"ENTITY\",        \"value\": \"${ENTITY}\"},
                    {\"name\": \"PROCESS_DATE\",  \"value\": \"${PROCESS_DATE}\"}
                ]
            }" \
            --query 'jobId' \
            --output text \
            --region "${AWS_REGION}")

        wait_for_batch_job "${JOB_ID}" "process-${ENTITY}"
    done
}

# ─── Stage: Transform (dbt) ───────────────────────────────────────────────────
run_transform() {
    log "Running dbt pipeline (target=${DBT_PROFILE})"
    cd "$(dirname "$0")/../dbt"

    dbt deps --quiet
    dbt source freshness --target "${DBT_PROFILE}"
    dbt run    --target "${DBT_PROFILE}" --select staging
    dbt run    --target "${DBT_PROFILE}" --select intermediate
    dbt run    --target "${DBT_PROFILE}" --select marts
    dbt test   --target "${DBT_PROFILE}"

    log "dbt pipeline complete"
}

# ─── Dispatch ─────────────────────────────────────────────────────────────────
case "${STAGE}" in
    ingest)    run_ingest ;;
    process)   run_process ;;
    transform) run_transform ;;
    all)
        run_ingest
        run_process
        run_transform
        ;;
    *) echo "Unknown stage: ${STAGE}. Valid: ingest | process | transform | all"; exit 1 ;;
esac

log "Pipeline completed successfully for stage=${STAGE} date=${PROCESS_DATE}"
