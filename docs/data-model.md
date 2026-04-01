# Data Model

## Source Entities

### orders
| Column | Type | Notes |
|---|---|---|
| order_id | VARCHAR PK | UUID from source API |
| customer_id | VARCHAR FK | References customers |
| status | VARCHAR | pending / confirmed / shipped / delivered / cancelled / refunded |
| total_amount | NUMERIC(18,2) | Order total in original currency |
| currency | VARCHAR(3) | ISO 4217 (USD, EUR, GBP…) |
| items | VARIANT | Array of {product_id, quantity, unit_price, discount_pct} |
| shipping_address | VARIANT | {street, city, country_code, postal_code} |
| created_at | TIMESTAMP_TZ | Order creation time |
| updated_at | TIMESTAMP_TZ | Last modification time (used as watermark) |

**Partitioning**: `year=/month=/day=` based on `created_at`
**Incremental key**: `updated_at`

---

### customers
| Column | Type | Notes |
|---|---|---|
| customer_id | VARCHAR PK | UUID from source |
| email | VARCHAR | Unique, normalized to lowercase |
| first_name | VARCHAR | |
| last_name | VARCHAR | |
| phone | VARCHAR | E.164 format after normalization |
| country_code | VARCHAR(2) | ISO 3166-1 alpha-2 |
| created_at | TIMESTAMP_TZ | |
| updated_at | TIMESTAMP_TZ | Watermark field |

---

### products
| Column | Type | Notes |
|---|---|---|
| product_id | VARCHAR PK | |
| name | VARCHAR | |
| category | VARCHAR | Normalized to lowercase |
| subcategory | VARCHAR | |
| price | NUMERIC(18,2) | Current selling price |
| cost | NUMERIC(18,2) | COGS |
| is_active | BOOLEAN | |
| created_at | TIMESTAMP_TZ | |

**Load strategy**: Full load weekly (products don't change frequently)

---

## dbt Model Lineage

```
raw_orders ──────────────────────────┐
                                     ├── stg_orders ──────┐
raw_orders (items array) ────────────┤                     │
                                     └── stg_order_items ──┤
raw_customers ──── stg_customers ────┤                     │
raw_products ───── stg_products  ────┤                     │
                                     │                     │
                    int_orders_enriched ←─────────────────┘
                    int_order_items_priced ←───────────────┘
                                     │
                    ┌────────────────┼────────────────────┐
                    ▼                ▼                     ▼
               fct_orders      dim_customers         dim_products
                    │                │
                    └────────────────┴──►  mart_sales_daily
                                         mart_customer_ltv
```

---

## mart_sales_daily — Key Metrics Definition

| Metric | Formula | Business Definition |
|---|---|---|
| gross_revenue | SUM(total_amount) | Total order value before returns |
| gross_margin | SUM(items_gross_margin) | Revenue minus COGS across all line items |
| gross_margin_pct | gross_margin / gross_revenue | Percentage margin |
| avg_order_value | AVG(total_amount) | Mean order size |
| completion_rate | completed_orders / total_orders | % of orders delivered (not cancelled) |
| wow_revenue_growth | (revenue_today - revenue_7d_ago) / revenue_7d_ago | Week-over-week growth |

---

## mart_customer_ltv — Churn Risk Definition

| Risk Level | Condition |
|---|---|
| low | days_since_last_order ≤ avg_days_between_orders × 1.5 |
| medium | avg × 1.5 < days_since_last_order ≤ avg × 2 |
| high | days_since_last_order > avg_days_between_orders × 2 |
| unknown | Only 1 order (no frequency baseline) |
