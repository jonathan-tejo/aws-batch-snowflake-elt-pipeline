{{
  config(
    materialized = 'view',
    description  = 'Exploded order line items from raw_orders.items array'
  )
}}

with source as (
    select * from {{ source('raw_ecommerce', 'raw_orders') }}
),

exploded as (
    -- Snowflake FLATTEN to unnest the items array
    select
        o.order_id,
        o.customer_id,
        o.created_at,

        item.value:product_id::varchar                  as product_id,
        item.value:quantity::int                        as quantity,
        cast(item.value:unit_price as numeric(18, 2))   as unit_price,
        coalesce(
            cast(item.value:discount_pct as numeric(5, 4)),
            0.0
        )                                               as discount_pct,

        -- Derived
        cast(item.value:unit_price as numeric(18, 2))
            * item.value:quantity::int
            * (1 - coalesce(cast(item.value:discount_pct as numeric(5, 4)), 0.0))
                                                        as line_total,

        o._processed_at

    from source o,
    lateral flatten(input => o.items) item

    where o.order_id is not null
      and item.value:product_id is not null
)

select * from exploded
