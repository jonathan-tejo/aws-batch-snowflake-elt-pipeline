# aws-batch-snowflake-elt-pipeline

> End-to-end ELT data platform for e-commerce analytics using AWS Batch, Snowflake, dbt, Spring Batch, and Terraform.

---

## Overview

This project implements a production-grade ELT pipeline that ingests e-commerce data (orders, customers, products) from external APIs, processes it through a three-layer architecture (Raw → Refine → Consumer), and exposes analytical models in Snowflake for BI consumption.

**What this demonstrates:**
- Batch data ingestion with incremental loading (Spring Batch)
- Cloud-native job orchestration with AWS Batch + Docker
- Analytical modeling with dbt (staging → intermediate → marts)
- Infrastructure as Code with Terraform (modular, reusable)
- Data quality enforcement at every layer

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        DATA SOURCES                             │
│         REST API (Orders) │ CSV (Products) │ API (Customers)    │
└──────────────┬────────────┴────────────────┴────────────────────┘
               │
               ▼
┌─────────────────────────────────────────────────────────────────┐
│                    INGESTION LAYER                              │
│                    Spring Batch (Java)                          │
│   - Incremental load via watermark (last_updated_at)           │
│   - Schema validation on read                                   │
│   - Retry logic (3 attempts, exponential backoff)              │
│   - Partitioned output: s3://raw/orders/year=*/month=*/day=*/  │
└──────────────────────────────┬──────────────────────────────────┘
                               │
                               ▼
┌─────────────────────────────────────────────────────────────────┐
│                  S3 RAW LAYER                                   │
│   s3://{project}-raw/                                          │
│   ├── orders/year=YYYY/month=MM/day=DD/                        │
│   ├── customers/year=YYYY/month=MM/day=DD/                     │
│   └── products/year=YYYY/month=MM/day=DD/                      │
└──────────────────────────────┬──────────────────────────────────┘
                               │
                               ▼
┌─────────────────────────────────────────────────────────────────┐
│                 PROCESSING LAYER                                │
│                 AWS Batch (Python + Docker)                     │
│   - Data cleaning (nulls, types, deduplication)                │
│   - Normalization (currencies, dates, phone formats)           │
│   - Referential integrity checks                               │
│   - Output: Parquet with Snappy compression                    │
└──────────────────────────────┬──────────────────────────────────┘
                               │
                               ▼
┌─────────────────────────────────────────────────────────────────┐
│                  S3 REFINE LAYER                                │
│   s3://{project}-refine/                                       │
│   ├── orders/year=YYYY/month=MM/day=DD/                        │
│   ├── customers/                                               │
│   └── products/                                                │
└──────────────────────────────┬──────────────────────────────────┘
                               │  (Snowflake COPY INTO via External Stage)
                               ▼
┌─────────────────────────────────────────────────────────────────┐
│                    SNOWFLAKE                                    │
│   ┌─────────────────────────────────────────────────────────┐  │
│   │  RAW_DB → dbt staging models (stg_*)                    │  │
│   ├─────────────────────────────────────────────────────────┤  │
│   │  ANALYTICS_DB.intermediate (int_*)                      │  │
│   ├─────────────────────────────────────────────────────────┤  │
│   │  ANALYTICS_DB.marts (fct_*, dim_*, mart_*)              │  │
│   └─────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘
```

### Pipeline Execution Flow

```
1. [Spring Batch]  Read API → Validate → Write JSON → s3://raw/
2. [AWS Batch]     Read s3://raw/ → Clean → Enrich → Write Parquet → s3://refine/
3. [Snowflake]     COPY INTO raw tables from external stage
4. [dbt run]       raw → staging → intermediate → marts
5. [dbt test]      Validate data quality on all models
```

---

## Stack

| Layer | Technology | Rationale |
|---|---|---|
| Ingestion | Spring Batch 5 | Battle-tested batch framework; native retry, skip, restart semantics |
| Job Execution | AWS Batch | Managed compute scaling; no cluster maintenance; integrates with ECR natively |
| Container Registry | Amazon ECR | Tight IAM integration; no auth complexity vs Docker Hub in production |
| Raw/Refine Storage | Amazon S3 | Cost-effective, durable object store; native Snowflake external stage support |
| Data Warehouse | Snowflake | Separation of compute/storage; zero-copy cloning for testing; native semi-structured support |
| Transformation | dbt Core | SQL-first, version-controlled transformations; lineage graph; built-in testing |
| IaC | Terraform | Multi-cloud portability; mature Snowflake provider; modular composition |
| Container Runtime | Docker | Reproducible environments; portable between local and AWS Batch |

**Why AWS Batch over Glue or EMR?**
- Glue: Higher cost for non-Spark workloads; opinionated runtime
- EMR: Over-engineered for GB-scale daily loads; cluster startup latency
- AWS Batch: Pay-per-second on Fargate; container-native; no framework lock-in

---

## Repository Structure

```
aws-batch-snowflake-elt-pipeline/
│
├── terraform/                          # Infrastructure as Code
│   ├── modules/
│   │   ├── s3/                        # S3 buckets (raw, refine)
│   │   ├── batch/                     # AWS Batch compute env, queue, job def
│   │   ├── ecr/                       # ECR repositories
│   │   ├── iam/                       # IAM roles and policies
│   │   └── snowflake_stage/           # Snowflake external stage + storage integration
│   ├── environments/
│   │   └── prod/                      # Production environment composition
│   ├── main.tf
│   ├── variables.tf
│   └── outputs.tf
│
├── spring-batch-app/                   # Java ingestion service
│   ├── src/main/java/com/dataplatform/ingestion/
│   │   ├── config/                    # Batch job configuration
│   │   ├── job/                       # Job beans and step definitions
│   │   ├── model/                     # Domain models
│   │   ├── reader/                    # ItemReaders (API, CSV)
│   │   ├── processor/                 # ItemProcessors (validation)
│   │   └── writer/                    # ItemWriters (S3)
│   ├── src/main/resources/
│   │   └── application.yml
│   ├── pom.xml
│   └── Dockerfile
│
├── batch-processor/                    # Python processing job (AWS Batch)
│   ├── src/
│   │   ├── processor.py               # Main entry point
│   │   ├── cleaners.py                # Data cleaning functions
│   │   ├── loaders.py                 # S3 read/write helpers
│   │   └── metrics.py                 # Execution metrics logging
│   ├── Dockerfile
│   └── requirements.txt
│
├── dbt/                               # dbt project
│   ├── models/
│   │   ├── staging/                   # Source-aligned models (1:1 with raw tables)
│   │   ├── intermediate/              # Business logic assembly
│   │   └── marts/                     # Consumer-facing fact/dim/mart tables
│   ├── tests/                         # Custom generic tests
│   ├── macros/                        # Reusable SQL macros
│   ├── dbt_project.yml
│   └── profiles.yml.example
│
├── scripts/
│   ├── bootstrap.sh                   # One-time environment setup
│   ├── deploy.sh                      # Full infrastructure deploy
│   ├── run_pipeline.sh                # Manual pipeline trigger
│   └── setup_snowflake.sql            # Snowflake DDL setup
│
├── docs/
│   ├── architecture.md                # Detailed architecture decisions
│   ├── data-model.md                  # Entity definitions, keys, lineage
│   └── runbook.md                     # Operational runbook
│
└── .github/
    └── workflows/
        └── ci.yml                     # CI: dbt compile + terraform validate
```

---

## Data Model

### Source Entities

| Entity | Source | Load Strategy | Grain |
|---|---|---|---|
| orders | REST API | Incremental (updated_at) | order_id |
| order_items | REST API (nested) | Incremental (order updated_at) | order_id + product_id |
| customers | REST API | Incremental (updated_at) | customer_id |
| products | CSV file | Full load (weekly) | product_id |

### dbt Model Layers

```
staging/
  stg_orders.sql            → cleaned orders from raw
  stg_order_items.sql       → exploded order line items
  stg_customers.sql         → cleaned customer records
  stg_products.sql          → cleaned product catalog

intermediate/
  int_orders_enriched.sql   → orders joined with customer + status logic
  int_order_items_priced.sql → line items with current price applied

marts/
  fct_orders.sql             → order fact table (grain: order_id)
  dim_customers.sql          → customer dimension (SCD Type 1)
  dim_products.sql           → product dimension
  mart_sales_daily.sql       → daily sales aggregate KPIs
  mart_customer_ltv.sql      → customer lifetime value metrics
```

---

## Prerequisites

```
- AWS CLI configured (aws configure)
- Terraform >= 1.5.0
- Docker Desktop
- Java 17 + Maven 3.9
- Python 3.11
- dbt-snowflake >= 1.7.0
- Snowflake account (trial works)
```

---

## Deployment Guide

### Step 1 — Bootstrap environment

```bash
cp .env.example .env
# Fill in: AWS_ACCOUNT_ID, SNOWFLAKE_ACCOUNT, SNOWFLAKE_PASSWORD, etc.

./scripts/bootstrap.sh
```

### Step 2 — Deploy infrastructure

```bash
cd terraform/environments/prod

terraform init
terraform plan -var-file=terraform.tfvars
terraform apply -var-file=terraform.tfvars
```

Resources created: 2 S3 buckets, ECR repos, AWS Batch compute env + queue + job definitions, IAM roles, Snowflake external stage.

### Step 3 — Build and push Docker images

```bash
# Get ECR login
aws ecr get-login-password --region us-east-1 | \
  docker login --username AWS --password-stdin \
  ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com

# Spring Batch ingestion image
cd spring-batch-app
docker build -t ecommerce-ingestion:latest .
docker tag ecommerce-ingestion:latest \
  ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com/ecommerce-ingestion:latest
docker push ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com/ecommerce-ingestion:latest

# Batch processor image
cd ../batch-processor
docker build -t ecommerce-processor:latest .
docker tag ecommerce-processor:latest \
  ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com/ecommerce-processor:latest
docker push ${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com/ecommerce-processor:latest
```

### Step 4 — Setup Snowflake schema

```bash
snowsql -a ${SNOWFLAKE_ACCOUNT} -u ${SNOWFLAKE_USER} \
  -f scripts/setup_snowflake.sql
```

### Step 5 — Run the pipeline

```bash
# Full pipeline (ingestion → processing → transformation)
./scripts/run_pipeline.sh --date 2024-01-15

# Individual stages
./scripts/run_pipeline.sh --stage ingest --date 2024-01-15
./scripts/run_pipeline.sh --stage process --date 2024-01-15
./scripts/run_pipeline.sh --stage transform --date 2024-01-15
```

### Step 6 — Run dbt

```bash
cd dbt
cp profiles.yml.example profiles.yml
# Edit profiles.yml with your Snowflake credentials

dbt deps
dbt run --select staging
dbt run --select intermediate
dbt run --select marts
dbt test
dbt docs generate && dbt docs serve
```

---

## Running Locally (Development)

```bash
# Run Spring Batch app locally (reads from mock API, writes to local /tmp)
cd spring-batch-app
mvn spring-boot:run -Dspring-boot.run.profiles=local

# Run batch processor locally (reads from local fixtures)
cd batch-processor
pip install -r requirements.txt
python src/processor.py --source local --date 2024-01-15

# Run dbt against dev target
cd dbt
dbt run --target dev
dbt test --target dev
```

---

## Technical Decisions and Trade-offs

### Incremental load strategy
Watermark-based incremental (`updated_at >= last_run_timestamp`) rather than CDC because:
- The source API supports filtering by `updated_at`
- CDC (Debezium) would require source DB access we don't have
- Accepted trade-off: late-arriving updates within same second may be missed (tolerable for daily batch)

### JSON in Raw, Parquet in Refine
- Raw preserves source fidelity; no transformation on write, simplifying audit/reprocessing
- Parquet in Refine enables columnar reads for downstream Snowflake COPY INTO and dbt

### Snowflake external stage vs direct COPY
Using an S3 external stage keeps data in S3 (cost), allows reprocessing without re-ingestion, and separates compute from storage concerns.

### dbt Core vs dbt Cloud
dbt Core is used to avoid Cloud licensing cost for a portfolio project. In production, dbt Cloud adds scheduling, observability, and team features worth the cost.

---

## Future Improvements

- [ ] Add Apache Airflow DAG for full orchestration (replace manual scripts)
- [ ] Implement SCD Type 2 on `dim_customers` for historical tracking
- [ ] Add data contracts (Great Expectations or dbt expectations package)
- [ ] Snowflake Dynamic Tables for near-realtime refresh on Consumer layer
- [ ] Terraform remote state in S3 + DynamoDB lock
- [ ] GitHub Actions CD pipeline for automated deploys on merge to main
- [ ] Cost alerting via AWS Budgets (Terraform-managed)

---

## Portfolio Notes

### What to highlight in CV/LinkedIn
- "Designed end-to-end ELT platform processing e-commerce data across Raw/Refine/Consumer layers on AWS"
- "Implemented incremental batch ingestion with Spring Batch achieving sub-30min daily load latency"
- "Authored 15+ dbt models with full test coverage enabling self-serve analytics in Snowflake"
- "Provisioned all cloud infrastructure (AWS Batch, S3, ECR, IAM) via modular Terraform"

### Interview questions this project generates
- Walk me through the incremental load strategy — how do you handle late-arriving data?
- Why did you choose AWS Batch over Glue or Lambda for the processing step?
- How does dbt handle schema changes? What's your strategy for breaking changes?
- What happens if the Spring Batch job fails mid-run? How do you ensure idempotency?
- How would you scale this to 100x data volume?
- How do you manage Snowflake costs as data grows?

---

## License

MIT
