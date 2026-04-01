{{
  config(
    materialized = 'view',
    description  = 'Cleaned customer master data'
  )
}}

with source as (
    select * from {{ source('raw_ecommerce', 'raw_customers') }}
),

renamed as (
    select
        customer_id,
        lower(trim(email))                              as email,
        trim(first_name)                                as first_name,
        trim(last_name)                                 as last_name,

        -- Derived
        trim(first_name) || ' ' || trim(last_name)      as full_name,

        lower(trim(country_code))                       as country_code,
        cast(created_at as timestamp_tz)                as created_at,
        cast(updated_at as timestamp_tz)                as updated_at,

        _processed_at

    from source
    where customer_id is not null
      and email is not null
)

select * from renamed
