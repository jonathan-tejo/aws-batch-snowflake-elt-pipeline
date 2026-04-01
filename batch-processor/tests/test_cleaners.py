"""
Unit tests for batch-processor cleaners.
Run with: pytest tests/ -v
"""

import pandas as pd
import pytest

import sys
import os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'src'))

from cleaners import clean_orders, clean_customers, clean_products


# ─── clean_orders ─────────────────────────────────────────────────────────────

class TestCleanOrders:

    def _base_order(self, **overrides):
        row = {
            "order_id":    "ORD-001",
            "customer_id": "CUST-001",
            "status":      "delivered",
            "total_amount": 99.99,
            "currency":    "usd",
            "created_at":  "2024-01-15T10:00:00Z",
            "updated_at":  "2024-01-15T12:00:00Z",
        }
        row.update(overrides)
        return row

    def test_valid_order_passes(self):
        df = pd.DataFrame([self._base_order()])
        clean, failed = clean_orders(df)
        assert len(clean) == 1
        assert len(failed) == 0

    def test_currency_normalized_to_uppercase(self):
        df = pd.DataFrame([self._base_order(currency="eur")])
        clean, _ = clean_orders(df)
        assert clean.iloc[0]["currency"] == "EUR"

    def test_order_id_trimmed(self):
        df = pd.DataFrame([self._base_order(order_id="  ORD-001  ")])
        clean, _ = clean_orders(df)
        assert clean.iloc[0]["order_id"] == "ORD-001"

    def test_null_order_id_goes_to_failed(self):
        df = pd.DataFrame([self._base_order(order_id=None)])
        clean, failed = clean_orders(df)
        assert len(clean) == 0
        assert len(failed) == 1

    def test_null_customer_id_goes_to_failed(self):
        df = pd.DataFrame([self._base_order(customer_id=None)])
        clean, failed = clean_orders(df)
        assert len(failed) == 1

    def test_negative_total_amount_goes_to_failed(self):
        df = pd.DataFrame([self._base_order(total_amount=-10.0)])
        clean, failed = clean_orders(df)
        assert len(failed) == 1

    def test_invalid_currency_format_goes_to_failed(self):
        df = pd.DataFrame([self._base_order(currency="DOLLARS")])
        clean, failed = clean_orders(df)
        assert len(failed) == 1

    def test_deduplication_keeps_latest_updated_at(self):
        rows = [
            self._base_order(order_id="ORD-001", updated_at="2024-01-15T08:00:00Z"),
            self._base_order(order_id="ORD-001", updated_at="2024-01-15T12:00:00Z"),
        ]
        df = pd.DataFrame(rows)
        clean, _ = clean_orders(df)
        assert len(clean) == 1
        # Should keep the record with the latest updated_at
        assert str(clean.iloc[0]["updated_at"]) > "2024-01-15 08"

    def test_mixed_valid_and_invalid(self):
        rows = [
            self._base_order(order_id="ORD-001"),
            self._base_order(order_id=None),
            self._base_order(order_id="ORD-003"),
        ]
        df = pd.DataFrame(rows)
        clean, failed = clean_orders(df)
        assert len(clean) == 2
        assert len(failed) == 1

    def test_processed_at_metadata_added(self):
        df = pd.DataFrame([self._base_order()])
        clean, _ = clean_orders(df)
        assert "_processed_at" in clean.columns


# ─── clean_customers ──────────────────────────────────────────────────────────

class TestCleanCustomers:

    def _base_customer(self, **overrides):
        row = {
            "customer_id": "CUST-001",
            "email":       "Alice@Example.COM",
            "first_name":  "Alice",
            "last_name":   "Smith",
            "country_code": "US",
            "created_at":  "2023-06-01T00:00:00Z",
        }
        row.update(overrides)
        return row

    def test_valid_customer_passes(self):
        df = pd.DataFrame([self._base_customer()])
        clean, failed = clean_customers(df)
        assert len(clean) == 1
        assert len(failed) == 0

    def test_email_normalized_to_lowercase(self):
        df = pd.DataFrame([self._base_customer(email="Alice@Example.COM")])
        clean, _ = clean_customers(df)
        assert clean.iloc[0]["email"] == "alice@example.com"

    def test_null_email_goes_to_failed(self):
        df = pd.DataFrame([self._base_customer(email=None)])
        clean, failed = clean_customers(df)
        assert len(failed) == 1

    def test_invalid_email_format_goes_to_failed(self):
        df = pd.DataFrame([self._base_customer(email="not-an-email")])
        clean, failed = clean_customers(df)
        assert len(failed) == 1

    def test_null_customer_id_goes_to_failed(self):
        df = pd.DataFrame([self._base_customer(customer_id=None)])
        clean, failed = clean_customers(df)
        assert len(failed) == 1


# ─── clean_products ───────────────────────────────────────────────────────────

class TestCleanProducts:

    def _base_product(self, **overrides):
        row = {
            "product_id": "PROD-001",
            "name":       "  Widget Pro  ",
            "category":   "Electronics",
            "price":      29.99,
            "cost":       12.00,
            "is_active":  True,
        }
        row.update(overrides)
        return row

    def test_valid_product_passes(self):
        df = pd.DataFrame([self._base_product()])
        clean, failed = clean_products(df)
        assert len(clean) == 1
        assert len(failed) == 0

    def test_name_trimmed(self):
        df = pd.DataFrame([self._base_product(name="  Widget Pro  ")])
        clean, _ = clean_products(df)
        assert clean.iloc[0]["name"] == "Widget Pro"

    def test_category_normalized_to_lowercase(self):
        df = pd.DataFrame([self._base_product(category="Electronics")])
        clean, _ = clean_products(df)
        assert clean.iloc[0]["category"] == "electronics"

    def test_zero_price_goes_to_failed(self):
        df = pd.DataFrame([self._base_product(price=0)])
        clean, failed = clean_products(df)
        assert len(failed) == 1

    def test_negative_price_goes_to_failed(self):
        df = pd.DataFrame([self._base_product(price=-5.0)])
        clean, failed = clean_products(df)
        assert len(failed) == 1

    def test_null_product_id_goes_to_failed(self):
        df = pd.DataFrame([self._base_product(product_id=None)])
        clean, failed = clean_products(df)
        assert len(failed) == 1

    def test_deduplication_removes_duplicate_product_ids(self):
        rows = [self._base_product(), self._base_product()]
        df = pd.DataFrame(rows)
        clean, _ = clean_products(df)
        assert len(clean) == 1

    def test_empty_dataframe_returns_empty(self):
        df = pd.DataFrame(columns=["product_id", "name", "price"])
        clean, failed = clean_products(df)
        assert len(clean) == 0
        assert len(failed) == 0
