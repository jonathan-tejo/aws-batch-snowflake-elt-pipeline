"""
AWS Batch processor: Raw → Refine

Reads NDJSON files from S3 raw bucket, applies cleaning and normalization,
and writes Parquet (Snappy) to S3 refine bucket.

Environment variables (injected by AWS Batch job definition):
    RAW_BUCKET    - Source S3 bucket (raw layer)
    REFINE_BUCKET - Destination S3 bucket (refine layer)
    AWS_REGION    - AWS region
    ENTITY        - Entity to process: orders | customers | products
    PROCESS_DATE  - Date to process in YYYY-MM-DD format
"""

import os
import sys
import logging
import argparse
from datetime import datetime, timezone

import boto3

from loaders import list_s3_objects, read_ndjson_from_s3, write_parquet_to_s3
from cleaners import clean_orders, clean_customers, clean_products
from metrics import ExecutionMetrics

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s - %(message)s",
    stream=sys.stdout,
)
log = logging.getLogger("processor")

ENTITY_CLEANERS = {
    "orders":    clean_orders,
    "customers": clean_customers,
    "products":  clean_products,
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--entity",       default=os.environ.get("ENTITY", "orders"))
    parser.add_argument("--process-date", default=os.environ.get("PROCESS_DATE",
                                                datetime.now(timezone.utc).strftime("%Y-%m-%d")))
    parser.add_argument("--source",       default="s3",  choices=["s3", "local"])
    args = parser.parse_args()

    raw_bucket    = os.environ["RAW_BUCKET"]
    refine_bucket = os.environ["REFINE_BUCKET"]
    entity        = args.entity
    process_date  = datetime.strptime(args.process_date, "%Y-%m-%d")

    if entity not in ENTITY_CLEANERS:
        log.error("Unknown entity '%s'. Valid: %s", entity, list(ENTITY_CLEANERS.keys()))
        sys.exit(1)

    metrics = ExecutionMetrics(entity=entity, process_date=process_date)
    metrics.start()

    try:
        log.info("Processing entity=%s date=%s", entity, args.process_date)

        # Build Hive-partitioned prefix for this date
        raw_prefix = (
            f"{entity}/"
            f"year={process_date.year}/"
            f"month={process_date.month:02d}/"
            f"day={process_date.day:02d}/"
        )

        s3_client = boto3.client("s3")

        # Discover all raw files for this partition
        raw_keys = list_s3_objects(s3_client, raw_bucket, raw_prefix)
        if not raw_keys:
            log.warning("No raw files found at s3://%s/%s — exiting cleanly", raw_bucket, raw_prefix)
            metrics.finish(records_read=0, records_written=0, records_failed=0)
            return

        log.info("Found %d raw files to process", len(raw_keys))

        # Read and combine all NDJSON files into a single DataFrame
        import pandas as pd
        frames = []
        for key in raw_keys:
            df = read_ndjson_from_s3(s3_client, raw_bucket, key)
            frames.append(df)
            metrics.add_read(len(df))

        raw_df = pd.concat(frames, ignore_index=True)
        log.info("Total raw records: %d", len(raw_df))

        # Apply entity-specific cleaning
        cleaner = ENTITY_CLEANERS[entity]
        clean_df, failed_df = cleaner(raw_df)

        metrics.add_failed(len(failed_df))
        log.info("Clean: %d | Failed: %d", len(clean_df), len(failed_df))

        if len(failed_df) > 0:
            log.warning("Writing %d failed records to dead-letter prefix", len(failed_df))
            dead_letter_key = (
                f"_dead_letter/{entity}/"
                f"year={process_date.year}/"
                f"month={process_date.month:02d}/"
                f"day={process_date.day:02d}/failed.parquet"
            )
            write_parquet_to_s3(s3_client, failed_df, refine_bucket, dead_letter_key)

        # Write clean data to refine bucket
        refine_key = (
            f"{entity}/"
            f"year={process_date.year}/"
            f"month={process_date.month:02d}/"
            f"day={process_date.day:02d}/data.parquet"
        )
        write_parquet_to_s3(s3_client, clean_df, refine_bucket, refine_key)
        metrics.add_written(len(clean_df))

        log.info("Written to s3://%s/%s", refine_bucket, refine_key)
        metrics.finish_success()

    except Exception as exc:
        log.exception("Processor failed: %s", exc)
        metrics.finish_failure(str(exc))
        sys.exit(1)


if __name__ == "__main__":
    main()
