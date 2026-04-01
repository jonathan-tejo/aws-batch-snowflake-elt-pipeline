# Architecture Decisions

## Why AWS Batch over AWS Glue?

**Glue** is purpose-built for Spark workloads and comes with opinionated data catalog integration. For this pipeline:

- Daily loads are measured in millions of rows (GBs), not TBs — no Spark needed
- Glue DPU pricing is expensive at low scale (~$0.44/DPU-hour, minimum 2 DPUs per job)
- Glue forces Python shell or PySpark; we want plain Python with full library control
- Glue cold starts are 1-3 minutes; AWS Batch Fargate cold starts are ~15s

**AWS Batch + Fargate** gives us:
- Container-native: any language, any library, exact dependency control
- Pay-per-second on Fargate with no minimum
- Same IAM/VPC model as the rest of the AWS stack
- Zero cluster maintenance (Fargate, not EC2)

**Trade-off accepted**: AWS Batch has no built-in data catalog integration. We compensate with explicit S3 key naming conventions (Hive-style partitions) and manual Snowflake COPY INTO calls.

---

## Why Raw as JSON, Refine as Parquet?

**Raw (JSON/NDJSON)**:
- Preserves source fidelity — no information lost during landing
- Schema-on-read: no migration needed if source adds fields
- Human-readable for debugging
- Audit-friendly: can always replay from raw

**Refine (Parquet + Snappy)**:
- Columnar format for efficient Snowflake COPY INTO (reads only needed columns)
- Snappy compression reduces S3 storage and transfer costs ~3-5x vs JSON
- Typed schema enforced at write time by PyArrow
- Compatible with any future Athena/Glue queries without format changes

---

## Why Snowflake External Stage vs. Direct API?

Two patterns exist for loading S3 data into Snowflake:

1. **External Stage + COPY INTO** (chosen): Data stays in S3 (S3 pricing), Snowflake reads on demand. Zero-copy cloning possible. Full reprocessing without re-ingestion.
2. **Snowflake Storage**: Data lives in Snowflake-managed S3. Simpler but more expensive at scale; no direct S3 access from other tools.

We chose External Stage because:
- S3 is the system of record — not Snowflake
- Multiple consumers can read refine data (future Athena, EMR use cases)
- Storage cost is controlled independently of Snowflake credits

---

## Why dbt Core (not dbt Cloud)?

dbt Cloud adds scheduling, a web UI, and team collaboration features. For a portfolio project:
- dbt Core is free and sufficient
- CI/CD can replace dbt Cloud scheduling (GitHub Actions `dbt run` on schedule)
- Documenting the tradeoff in interviews is a positive signal — it shows cost awareness

---

## Incremental Load Strategy

### Watermark-based (implemented)
- Read `updated_at >= last_successful_run_ts` from source API
- Simple to implement; works when source supports filter-by-update-time
- Limitation: records updated within the same second at run boundary may be missed

### Alternatives considered:
- **CDC (Change Data Capture)**: Would require Debezium + Kafka; we don't have source DB access
- **Full load with merge**: Safe but expensive at scale; rejected for orders (grows unbounded)
- **Snapshot**: Appropriate for small, slowly-changing dimensions (products uses full load for this reason)

---

## Data Layer Responsibilities

| Layer | Owner | SLA | Schema contract |
|---|---|---|---|
| Raw | Spring Batch / AWS Batch | Best-effort (source availability) | None — source schema |
| Refine | AWS Batch processor | Within 2h of raw load | Typed, documented, no nulls on key fields |
| Consumer | dbt | Within 4h of raw load | Stable, versioned, documented in dbt |

Schema changes in Raw → no action needed.
Schema changes in Refine → update cleaner + dbt staging model together.
Schema changes in Consumer → follows dbt versioning conventions (new model, deprecate old).
