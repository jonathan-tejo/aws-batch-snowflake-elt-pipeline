{{
  config(
    materialized = 'view',
    description  = 'Cleaned product catalog'
  )
}}

with source as (
    select * from {{ source('raw_ecommerce', 'raw_products') }}
),

renamed as (
    select
        product_id,
        trim(name)                                      as product_name,
        lower(trim(category))                           as category,
        lower(trim(subcategory))                        as subcategory,
        cast(price as numeric(18, 2))                   as unit_price,
        cast(cost  as numeric(18, 2))                   as unit_cost,

        -- Derived
        case
            when cost > 0 then round((price - cost) / price, 4)
            else null
        end                                             as gross_margin_pct,

        coalesce(is_active, true)                       as is_active,
        cast(created_at as timestamp_tz)                as created_at,

        _processed_at

    from source
    where product_id is not null
      and price > 0
)

select * from renamed
