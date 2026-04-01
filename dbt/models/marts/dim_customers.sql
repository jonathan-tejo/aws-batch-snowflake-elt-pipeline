{{
  config(
    materialized = 'table',
    description  = 'Customer dimension — SCD Type 1 (current state only)'
  )
}}

-- SCD Type 1: latest record wins.
-- If historical tracking is needed in the future, this model can be converted
-- to SCD Type 2 using the dbt_utils snapshot approach.

with customers as (
    select * from {{ ref('stg_customers') }}
),

order_stats as (
    select
        customer_id,
        count(*)                                        as lifetime_order_count,
        sum(total_amount)                               as lifetime_revenue,
        min(created_at)                                 as first_order_at,
        max(created_at)                                 as last_order_at
    from {{ ref('fct_orders') }}
    where not is_cancelled
    group by customer_id
),

final as (
    select
        {{ dbt_utils.generate_surrogate_key(['c.customer_id']) }}
                                                        as customer_key,

        c.customer_id,
        c.email,
        c.first_name,
        c.last_name,
        c.full_name,
        c.country_code,
        c.created_at                                    as customer_since,

        -- Derived customer segment
        case
            when coalesce(os.lifetime_revenue, 0) >= 5000 then 'vip'
            when coalesce(os.lifetime_revenue, 0) >= 1000 then 'regular'
            when coalesce(os.lifetime_revenue, 0) >  0    then 'new'
            else 'prospect'
        end                                             as customer_segment,

        -- Order stats
        coalesce(os.lifetime_order_count, 0)            as lifetime_order_count,
        coalesce(os.lifetime_revenue,     0)            as lifetime_revenue,
        os.first_order_at,
        os.last_order_at,

        -- Days since last order
        datediff('day', os.last_order_at, current_timestamp())
                                                        as days_since_last_order

    from customers c
    left join order_stats os on c.customer_id = os.customer_id
)

select * from final
