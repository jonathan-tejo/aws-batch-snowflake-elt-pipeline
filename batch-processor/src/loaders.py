"""S3 read/write helpers for NDJSON and Parquet."""

import io
import json
import logging
from typing import List

import boto3
import pandas as pd
import pyarrow as pa
import pyarrow.parquet as pq

log = logging.getLogger("loaders")


def list_s3_objects(s3_client, bucket: str, prefix: str) -> List[str]:
    """Return all S3 object keys under the given prefix."""
    keys = []
    paginator = s3_client.get_paginator("list_objects_v2")

    for page in paginator.paginate(Bucket=bucket, Prefix=prefix):
        for obj in page.get("Contents", []):
            if not obj["Key"].endswith("/"):
                keys.append(obj["Key"])

    return keys


def read_ndjson_from_s3(s3_client, bucket: str, key: str) -> pd.DataFrame:
    """Download an NDJSON file from S3 and return as a DataFrame."""
    log.debug("Reading s3://%s/%s", bucket, key)

    response = s3_client.get_object(Bucket=bucket, Key=key)
    body     = response["Body"].read().decode("utf-8")

    records = []
    for line_num, line in enumerate(body.splitlines(), start=1):
        line = line.strip()
        if not line:
            continue
        try:
            records.append(json.loads(line))
        except json.JSONDecodeError as e:
            log.warning("Skipping invalid JSON on line %d of %s: %s", line_num, key, e)

    return pd.DataFrame(records)


def write_parquet_to_s3(s3_client, df: pd.DataFrame, bucket: str, key: str) -> None:
    """Write a DataFrame as Snappy-compressed Parquet to S3."""
    log.debug("Writing %d rows to s3://%s/%s", len(df), bucket, key)

    table  = pa.Table.from_pandas(df, preserve_index=False)
    buffer = io.BytesIO()

    pq.write_table(table, buffer, compression="snappy")
    buffer.seek(0)

    s3_client.put_object(
        Bucket=bucket,
        Key=key,
        Body=buffer.getvalue(),
        ContentType="application/octet-stream",
    )
    log.info("Wrote Parquet to s3://%s/%s (%d bytes)", bucket, key, buffer.tell())
