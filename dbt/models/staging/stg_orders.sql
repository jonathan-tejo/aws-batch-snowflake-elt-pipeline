{{
  config(
    materialized = 'view',
    description  = 'Cleaned and typed order records from raw source'
  )
}}

with source as (
    select * from {{ source('raw_ecommerce', 'raw_orders') }}
),

renamed as (
    select
        -- Keys
        order_id                                        as order_id,
        customer_id                                     as customer_id,

        -- Status — normalize to lowercase
        lower(trim(status))                             as order_status,

        -- Financials
        cast(total_amount as numeric(18, 2))            as total_amount,
        upper(trim(currency))                           as currency_code,

        -- Timestamps
        cast(created_at  as timestamp_tz)               as created_at,
        cast(updated_at  as timestamp_tz)               as updated_at,

        -- Shipping address (semi-structured → typed columns)
        shipping_address:city::varchar                  as shipping_city,
        shipping_address:country_code::varchar(3)       as shipping_country_code,
        shipping_address:postal_code::varchar           as shipping_postal_code,

        -- Metadata
        _processed_at,
        _source

    from source
    where order_id is not null
      and customer_id is not null
)

select * from renamed
