-- ─────────────────────────────────────────────────────────────────────────────
-- setup_snowflake.sql
-- One-time Snowflake DDL setup (run as SYSADMIN or ACCOUNTADMIN)
-- ─────────────────────────────────────────────────────────────────────────────

USE ROLE SYSADMIN;

-- ─── Raw tables ───────────────────────────────────────────────────────────────
-- These are populated by COPY INTO from the S3 external stage.
-- Columns use VARIANT for the semi-structured fields (items array, addresses).

USE DATABASE ECOMMERCE_ELT_RAW_DB;
USE SCHEMA ECOMMERCE;

CREATE TABLE IF NOT EXISTS raw_orders (
    order_id         VARCHAR       NOT NULL,
    customer_id      VARCHAR       NOT NULL,
    status           VARCHAR,
    total_amount     NUMBER(18, 2),
    currency         VARCHAR(3),
    items            VARIANT,                   -- Array of order line items
    shipping_address VARIANT,                   -- Nested address object
    created_at       TIMESTAMP_TZ,
    updated_at       TIMESTAMP_TZ,
    _processed_at    TIMESTAMP_TZ DEFAULT CURRENT_TIMESTAMP(),
    _source          VARCHAR       DEFAULT 'orders_api',
    _load_date       DATE          DEFAULT CURRENT_DATE()
);

CREATE TABLE IF NOT EXISTS raw_customers (
    customer_id  VARCHAR     NOT NULL,
    email        VARCHAR     NOT NULL,
    first_name   VARCHAR,
    last_name    VARCHAR,
    phone        VARCHAR,
    country_code VARCHAR(3),
    created_at   TIMESTAMP_TZ,
    updated_at   TIMESTAMP_TZ,
    _processed_at TIMESTAMP_TZ DEFAULT CURRENT_TIMESTAMP(),
    _load_date   DATE DEFAULT CURRENT_DATE()
);

CREATE TABLE IF NOT EXISTS raw_products (
    product_id   VARCHAR     NOT NULL,
    name         VARCHAR,
    category     VARCHAR,
    subcategory  VARCHAR,
    price        NUMBER(18, 2),
    cost         NUMBER(18, 2),
    is_active    BOOLEAN,
    created_at   TIMESTAMP_TZ,
    _processed_at TIMESTAMP_TZ DEFAULT CURRENT_TIMESTAMP(),
    _load_date   DATE DEFAULT CURRENT_DATE()
);

-- ─── Load procedure: COPY INTO from external stage ────────────────────────────
-- Call this after each AWS Batch processor run.

CREATE OR REPLACE PROCEDURE load_from_s3(entity VARCHAR, process_date DATE)
RETURNS VARCHAR
LANGUAGE JAVASCRIPT
AS
$$
    var target_table = 'raw_' + ENTITY.toLowerCase();
    var s3_path      = ENTITY.toLowerCase()
        + '/year='  + PROCESS_DATE.getFullYear()
        + '/month=' + String(PROCESS_DATE.getMonth() + 1).padStart(2, '0')
        + '/day='   + String(PROCESS_DATE.getDate()).padStart(2, '0')
        + '/';

    var sql = `
        COPY INTO ${target_table}
        FROM @S3_REFINE_STAGE/${s3_path}
        FILE_FORMAT = (TYPE = PARQUET)
        MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
        ON_ERROR = ABORT_STATEMENT
        PURGE = FALSE
    `;

    var stmt    = snowflake.createStatement({ sqlText: sql });
    var result  = stmt.execute();
    result.next();
    return 'Loaded: ' + result.getColumnValue('rows_loaded') + ' rows';
$$;

-- Usage:
-- CALL load_from_s3('orders',    '2024-01-15'::DATE);
-- CALL load_from_s3('customers', '2024-01-15'::DATE);
-- CALL load_from_s3('products',  '2024-01-15'::DATE);

-- ─── dbt service role ─────────────────────────────────────────────────────────
-- Minimum privileges for dbt to run transformations

USE ROLE ACCOUNTADMIN;

CREATE ROLE IF NOT EXISTS TRANSFORMER_ROLE;

GRANT USAGE  ON WAREHOUSE TRANSFORMING_WH TO ROLE TRANSFORMER_ROLE;
GRANT USAGE  ON DATABASE  ECOMMERCE_ELT_RAW_DB TO ROLE TRANSFORMER_ROLE;
GRANT SELECT ON ALL TABLES IN SCHEMA ECOMMERCE_ELT_RAW_DB.ECOMMERCE TO ROLE TRANSFORMER_ROLE;
GRANT FUTURE SELECT ON TABLES IN SCHEMA ECOMMERCE_ELT_RAW_DB.ECOMMERCE TO ROLE TRANSFORMER_ROLE;

GRANT USAGE  ON DATABASE ECOMMERCE_ELT_ANALYTICS_DB TO ROLE TRANSFORMER_ROLE;
GRANT ALL    ON SCHEMA   ECOMMERCE_ELT_ANALYTICS_DB.STAGING      TO ROLE TRANSFORMER_ROLE;
GRANT ALL    ON SCHEMA   ECOMMERCE_ELT_ANALYTICS_DB.INTERMEDIATE TO ROLE TRANSFORMER_ROLE;
GRANT ALL    ON SCHEMA   ECOMMERCE_ELT_ANALYTICS_DB.MARTS        TO ROLE TRANSFORMER_ROLE;
GRANT ALL    ON ALL TABLES IN DATABASE ECOMMERCE_ELT_ANALYTICS_DB TO ROLE TRANSFORMER_ROLE;
GRANT ALL    ON FUTURE TABLES IN DATABASE ECOMMERCE_ELT_ANALYTICS_DB TO ROLE TRANSFORMER_ROLE;

-- Create dbt service user
CREATE USER IF NOT EXISTS DBT_SVC_USER
    PASSWORD      = 'REPLACE_ME'
    DEFAULT_ROLE  = TRANSFORMER_ROLE
    DEFAULT_WAREHOUSE = TRANSFORMING_WH
    MUST_CHANGE_PASSWORD = FALSE;

GRANT ROLE TRANSFORMER_ROLE TO USER DBT_SVC_USER;
