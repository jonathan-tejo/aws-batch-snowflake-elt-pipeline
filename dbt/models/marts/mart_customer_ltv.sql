{{
  config(
    materialized = 'table',
    description  = 'Customer lifetime value analysis — one row per customer'
  )
}}

with customers as (
    select * from {{ ref('dim_customers') }}
),

orders as (
    select * from {{ ref('fct_orders') }}
    where not is_cancelled
),

customer_orders as (
    select
        customer_id,
        count(*)                                        as order_count,
        sum(total_amount)                               as total_revenue,
        avg(total_amount)                               as avg_order_value,
        min(order_date)                                 as first_order_date,
        max(order_date)                                 as last_order_date,
        datediff('day', min(order_date), max(order_date))
                                                        as customer_lifespan_days,

        -- Average days between orders (purchase frequency)
        case
            when count(*) > 1
            then datediff('day', min(order_date), max(order_date)) / (count(*) - 1)
            else null
        end                                             as avg_days_between_orders,

        -- Product diversity
        sum(distinct_product_count)                     as total_distinct_products_purchased,
        count(distinct shipping_country_code)           as countries_ordered_from

    from orders
    group by customer_id
),

ltv as (
    select
        c.customer_key,
        c.customer_id,
        c.email,
        c.full_name,
        c.country_code,
        c.customer_since,
        c.customer_segment,

        co.order_count,
        co.total_revenue                                as historical_ltv,
        co.avg_order_value,
        co.first_order_date,
        co.last_order_date,
        co.customer_lifespan_days,
        co.avg_days_between_orders,
        co.total_distinct_products_purchased,

        -- Predicted annual revenue (simple: avg order value × expected orders per year)
        -- In production: replace with ML model output joined here
        case
            when co.avg_days_between_orders > 0
            then co.avg_order_value * (365.0 / co.avg_days_between_orders)
            else co.avg_order_value
        end                                             as predicted_annual_revenue,

        -- Churn risk proxy: days since last order vs avg cadence
        datediff('day', co.last_order_date, current_date())
                                                        as days_since_last_order,
        case
            when co.avg_days_between_orders is null then 'unknown'
            when datediff('day', co.last_order_date, current_date()) > co.avg_days_between_orders * 2
            then 'high'
            when datediff('day', co.last_order_date, current_date()) > co.avg_days_between_orders * 1.5
            then 'medium'
            else 'low'
        end                                             as churn_risk

    from customers c
    inner join customer_orders co on c.customer_id = co.customer_id
)

select * from ltv
