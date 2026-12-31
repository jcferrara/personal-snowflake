with source as (
    select * from {{ source('transaction_categorizer', 'claude_merchant_categories') }}
),
renamed as (
    select
        -- ids
        categorization_key,
        category_id,
        -- strings
        merchant_name,
        confidence as category_confidence,
        model_name,
        -- timestamps
        categorized_at
    from source
)
select * from renamed
