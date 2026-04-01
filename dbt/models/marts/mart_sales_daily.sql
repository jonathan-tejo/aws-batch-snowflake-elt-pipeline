{{
  config(
    materialized  = 'table',
    cluster_by    = ['order_date'],
    description   = 'Daily sales KPIs — primary analytics mart for BI dashboards'
  )
}}

with orders as (
    select * from {{ ref('fct_orders') }}
    where not is_cancelled
),

daily as (
    select
        order_date,
        shipping_country_code                           as country_code,

        -- Volume KPIs
        count(distinct order_id)                        as total_orders,
        count(distinct customer_id)                     as unique_customers,
        sum(total_units)                                as total_units_sold,

        -- Revenue KPIs
        sum(total_amount)                               as gross_revenue,
        sum(items_gross_margin)                         as gross_margin,
        avg(total_amount)                               as avg_order_value,
        median(total_amount)                            as median_order_value,

        -- Margin
        case
            when sum(total_amount) > 0
            then sum(items_gross_margin) / sum(total_amount)
            else null
        end                                             as gross_margin_pct,

        -- Conversion quality
        count_if(is_completed)                          as completed_orders,
        count_if(is_completed) / nullif(count(*), 0)    as completion_rate,

        -- New vs returning
        count_if(customer_age_days_at_order = 0)        as new_customer_orders,
        count_if(customer_age_days_at_order > 0)        as returning_customer_orders

    from orders
    group by 1, 2
),

with_wow as (
    select
        *,
        lag(gross_revenue, 7) over (
            partition by country_code
            order by order_date
        )                                               as gross_revenue_7d_ago,

        sum(gross_revenue) over (
            partition by country_code
            order by order_date
            rows between 6 preceding and current row
        )                                               as gross_revenue_7d_rolling

    from daily
)

select
    *,
    case
        when gross_revenue_7d_ago > 0
        then (gross_revenue - gross_revenue_7d_ago) / gross_revenue_7d_ago
        else null
    end                                                 as wow_revenue_growth

from with_wow
order by order_date desc, country_code
