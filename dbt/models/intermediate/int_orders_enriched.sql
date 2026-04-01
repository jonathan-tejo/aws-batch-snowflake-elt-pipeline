{{
  config(
    materialized = 'ephemeral',
    description  = 'Orders enriched with customer data and derived status flags'
  )
}}

with orders as (
    select * from {{ ref('stg_orders') }}
),

customers as (
    select * from {{ ref('stg_customers') }}
),

enriched as (
    select
        o.order_id,
        o.customer_id,
        o.order_status,
        o.total_amount,
        o.currency_code,
        o.created_at,
        o.updated_at,
        o.shipping_city,
        o.shipping_country_code,

        -- Customer attributes
        c.email                                         as customer_email,
        c.full_name                                     as customer_name,
        c.country_code                                  as customer_country_code,
        c.created_at                                    as customer_since,

        -- Derived flags
        o.order_status in ('delivered')                 as is_completed,
        o.order_status in ('cancelled', 'refunded')     as is_cancelled,

        -- Days to process (for SLA monitoring)
        datediff('day', o.created_at, o.updated_at)     as days_to_last_update,

        -- Customer tenure at time of order
        datediff('day', c.created_at, o.created_at)     as customer_age_days_at_order

    from orders o
    left join customers c
        on o.customer_id = c.customer_id
)

select * from enriched
