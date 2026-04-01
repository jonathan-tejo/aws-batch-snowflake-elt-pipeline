{{
  config(
    materialized = 'ephemeral',
    description  = 'Order items joined with current product data for enriched line-level analysis'
  )
}}

with items as (
    select * from {{ ref('stg_order_items') }}
),

products as (
    select * from {{ ref('stg_products') }}
),

priced as (
    select
        i.order_id,
        i.customer_id,
        i.product_id,
        i.quantity,
        i.unit_price,
        i.discount_pct,
        i.line_total,

        -- Product attributes at time of reporting
        p.product_name,
        p.category,
        p.subcategory,
        p.unit_cost,

        -- Margin on this line item
        case
            when p.unit_cost is not null and p.unit_cost > 0
            then i.line_total - (p.unit_cost * i.quantity)
            else null
        end                                             as line_gross_margin,

        case
            when p.unit_cost is not null and i.line_total > 0
            then (i.line_total - (p.unit_cost * i.quantity)) / i.line_total
            else null
        end                                             as line_gross_margin_pct,

        i.created_at,
        i._processed_at

    from items i
    left join products p
        on i.product_id = p.product_id
)

select * from priced
