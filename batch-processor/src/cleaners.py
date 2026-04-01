"""
Data cleaning functions for each entity.

Each cleaner receives a raw DataFrame and returns (clean_df, failed_df).
The contract: every record is either clean or failed — nothing is silently dropped.
"""

import logging
from typing import Tuple

import pandas as pd

log = logging.getLogger("cleaners")


def clean_orders(df: pd.DataFrame) -> Tuple[pd.DataFrame, pd.DataFrame]:
    """
    Clean order records.

    Rules applied:
    - Required fields: order_id, customer_id, created_at, total_amount, currency
    - total_amount must be >= 0
    - currency must be a 3-char ISO code
    - Deduplicate by order_id (keep latest updated_at)
    - Normalize currency to uppercase
    - Parse created_at / updated_at as UTC timestamps
    """
    original_count = len(df)
    failed_mask = pd.Series(False, index=df.index)

    required = ["order_id", "customer_id", "created_at", "total_amount", "currency"]
    for col in required:
        if col not in df.columns:
            df[col] = None
        failed_mask |= df[col].isna() | (df[col].astype(str).str.strip() == "")

    # Numeric validation on non-failed rows
    valid = ~failed_mask
    if valid.any():
        df.loc[valid, "total_amount"] = pd.to_numeric(
            df.loc[valid, "total_amount"], errors="coerce"
        )
        failed_mask |= (df["total_amount"].isna() | (df["total_amount"] < 0))

    # Currency format check
    if "currency" in df.columns:
        failed_mask |= ~df["currency"].str.match(r"^[A-Za-z]{3}$", na=True)

    failed_df = df[failed_mask].copy()
    clean_df  = df[~failed_mask].copy()

    # Normalize
    clean_df["currency"]   = clean_df["currency"].str.upper()
    clean_df["order_id"]   = clean_df["order_id"].str.strip()
    clean_df["customer_id"] = clean_df["customer_id"].str.strip()

    # Parse timestamps
    for ts_col in ["created_at", "updated_at"]:
        if ts_col in clean_df.columns:
            clean_df[ts_col] = pd.to_datetime(clean_df[ts_col], utc=True, errors="coerce")

    # Deduplicate: keep latest updated_at per order_id
    if "updated_at" in clean_df.columns:
        before_dedup = len(clean_df)
        clean_df = (
            clean_df
            .sort_values("updated_at", ascending=False)
            .drop_duplicates(subset=["order_id"], keep="first")
        )
        log.info("Deduplication removed %d duplicate order records", before_dedup - len(clean_df))

    # Metadata columns
    clean_df["_processed_at"] = pd.Timestamp.utcnow()
    clean_df["_source"]       = "orders_api"

    log.info("clean_orders: in=%d clean=%d failed=%d", original_count, len(clean_df), len(failed_df))
    return clean_df, failed_df


def clean_customers(df: pd.DataFrame) -> Tuple[pd.DataFrame, pd.DataFrame]:
    """Clean customer records."""
    original_count = len(df)
    failed_mask = pd.Series(False, index=df.index)

    required = ["customer_id", "email"]
    for col in required:
        if col not in df.columns:
            df[col] = None
        failed_mask |= df[col].isna() | (df[col].astype(str).str.strip() == "")

    # Basic email format check
    if "email" in df.columns:
        failed_mask |= ~df["email"].str.contains(r"^[^@]+@[^@]+\.[^@]+$", na=True)

    failed_df = df[failed_mask].copy()
    clean_df  = df[~failed_mask].copy()

    clean_df["customer_id"] = clean_df["customer_id"].str.strip()
    clean_df["email"]       = clean_df["email"].str.lower().str.strip()

    if "phone" in clean_df.columns:
        # Strip non-numeric characters from phone numbers
        clean_df["phone"] = clean_df["phone"].str.replace(r"[^\d+]", "", regex=True)

    for ts_col in ["created_at", "updated_at"]:
        if ts_col in clean_df.columns:
            clean_df[ts_col] = pd.to_datetime(clean_df[ts_col], utc=True, errors="coerce")

    clean_df = clean_df.drop_duplicates(subset=["customer_id"], keep="first")
    clean_df["_processed_at"] = pd.Timestamp.utcnow()

    log.info("clean_customers: in=%d clean=%d failed=%d", original_count, len(clean_df), len(failed_df))
    return clean_df, failed_df


def clean_products(df: pd.DataFrame) -> Tuple[pd.DataFrame, pd.DataFrame]:
    """Clean product catalog records."""
    original_count = len(df)
    failed_mask = pd.Series(False, index=df.index)

    required = ["product_id", "name", "price"]
    for col in required:
        if col not in df.columns:
            df[col] = None
        failed_mask |= df[col].isna() | (df[col].astype(str).str.strip() == "")

    valid = ~failed_mask
    if valid.any():
        df.loc[valid, "price"] = pd.to_numeric(df.loc[valid, "price"], errors="coerce")
        failed_mask |= df["price"].isna() | (df["price"] <= 0)

    failed_df = df[failed_mask].copy()
    clean_df  = df[~failed_mask].copy()

    clean_df["product_id"] = clean_df["product_id"].str.strip()
    clean_df["name"]       = clean_df["name"].str.strip()

    if "category" in clean_df.columns:
        clean_df["category"] = clean_df["category"].str.lower().str.strip()

    clean_df = clean_df.drop_duplicates(subset=["product_id"], keep="first")
    clean_df["_processed_at"] = pd.Timestamp.utcnow()

    log.info("clean_products: in=%d clean=%d failed=%d", original_count, len(clean_df), len(failed_df))
    return clean_df, failed_df
