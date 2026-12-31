with source as (
    select * from {{ source('google_drive', 'transaction_override_files') }}
),
flattened as (
    select
        -- ids
        source.natural_key || '-' || override_entries.index as transaction_override_id,
        source.natural_key as file_id,
        nullif(trim(override_entries.value:transaction_id::string), '') as transaction_id,
        -- strings
        source.raw_data:file_name::string as file_name,
        nullif(trim(override_entries.value:merchant_name::string), '') as merchant_name,
        nullif(trim(override_entries.value:category::string), '') as category,
        nullif(trim(override_entries.value:sub_category::string), '') as sub_category,
        override_entries.value:note::string as override_note,
        -- numerics
        override_entries.index as entry_number,
        -- timestamps
        source.raw_data:created_at::timestamp_tz::timestamp_ntz as created_at,
        -- lineage
        source.extracted_at::timestamp_ntz as extracted_at,
        source.source_method
    from source,
        lateral flatten(input => source.raw_data:overrides) as override_entries
)
select * from flattened
