with source as (
    select * from {{ source('plaid', 'transactions') }}
),
renamed as (
    select
        -- ids
        natural_key as transaction_id,
        raw_data:account_id::string as account_id,
        raw_data:item_id::string as item_id,
        raw_data:pending_transaction_id::string as pending_transaction_id,
        raw_data:merchant_entity_id::string as merchant_entity_id,
        -- strings
        raw_data:name::string as transaction_name,
        raw_data:merchant_name::string as merchant_name,
        raw_data:website::string as merchant_website,
        raw_data:personal_finance_category.primary::string as category_primary,
        raw_data:personal_finance_category.detailed::string as category_detailed,
        raw_data:personal_finance_category.confidence_level::string as category_confidence_level,
        raw_data:transaction_code::string as transaction_code,
        raw_data:payment_channel::string as payment_channel,
        raw_data:check_number::string as check_number,
        raw_data:location.address::string as merchant_address,
        raw_data:location.city::string as merchant_city,
        raw_data:location.region::string as merchant_region,
        raw_data:location.postal_code::string as merchant_postal_code,
        raw_data:location.store_number::string as merchant_store_number,
        raw_data:iso_currency_code::string as iso_currency_code,
        -- numerics
        raw_data:amount::number(38, 2) as amount,
        raw_data:location.lat::float as merchant_latitude,
        raw_data:location.lon::float as merchant_longitude,
        -- booleans
        raw_data:pending::boolean as is_pending,
        -- removed rows are tombstones the extractor lands instead of deleting
        coalesce(raw_data:removed::boolean, false) as is_removed,
        -- dates
        raw_data:date::date as transaction_date,
        raw_data:authorized_date::date as authorized_date,
        -- lineage
        extracted_at::timestamp_ntz as extracted_at,
        source_method
    from source
)
select * from renamed
