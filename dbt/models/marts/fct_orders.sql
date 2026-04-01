{{
  config(
    materialized  = 'table',
    cluster_by    = ['order_date'],
    description   = 'Order fact table — grain: one row per order'
  )
}}

with orders as (
    select * from {{ ref('int_orders_enriched') }}
),

items_agg as (
    select
        order_id,
        count(distinct product_id)      as distinct_product_count,
        sum(quantity)                   as total_units,
        sum(line_total)                 as items_total,
        sum(line_gross_margin)          as items_gross_margin,
        avg(line_gross_margin_pct)      as avg_margin_pct
    from {{ ref('int_order_items_priced') }}
    group by order_id
),

final as (
    select
        -- Surrogate key
        {{ dbt_utils.generate_surrogate_key(['o.order_id']) }}
                                                        as order_key,

        -- Natural key
        o.order_id,

        -- Foreign keys
        o.customer_id,

        -- Date dimension key (YYYYMMDD integer)
        to_number(to_char(o.created_at, 'YYYYMMDD'))    as order_date_key,
        cast(o.created_at as date)                      as order_date,

        -- Order attributes
        o.order_status,
        o.is_completed,
        o.is_cancelled,
        o.currency_code,
        o.shipping_city,
        o.shipping_country_code,

        -- Financials
        o.total_amount,
        ia.items_total,
        ia.items_gross_margin,
        ia.avg_margin_pct,

        -- Items
        ia.distinct_product_count,
        ia.total_units,

        -- Customer context
        o.customer_name,
        o.customer_email,
        o.customer_country_code,
        o.customer_age_days_at_order,

        -- Timestamps
        o.created_at,
        o.updated_at

    from orders o
    left join items_agg ia on o.order_id = ia.order_id
)

select * from final
