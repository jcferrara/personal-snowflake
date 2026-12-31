{{ config(materialized = 'view') }}

with

{{
    import_models(
        refs = [
            ref('stg_google_drive__transaction_overrides'),
            ref('transaction_categories')
        ],
        ctes = ['transaction_overrides', 'transaction_categories']
    )
}},

/* Look up each override's category in the category list. An entry with an
   unknown category or no target is kept but marked invalid. */
overrides_with_categories as (

    select
        transaction_overrides.transaction_override_id,
        transaction_categories.category_id,
        transaction_overrides.transaction_id,
        iff(transaction_overrides.transaction_id is not null, 'transaction', 'merchant') as override_scope,
        coalesce(
            transaction_overrides.transaction_id,
            nullif(regexp_replace(lower(transaction_overrides.merchant_name), '[^a-z0-9]', ''), '')
        ) as override_target_key,
        transaction_overrides.merchant_name,
        transaction_overrides.category,
        transaction_overrides.sub_category,
        transaction_overrides.override_note,
        transaction_overrides.entry_number,
        transaction_categories.category_id is not null and override_target_key is not null as is_valid,
        transaction_overrides.created_at
    from transaction_overrides
    left join transaction_categories
        on lower(transaction_overrides.category) = lower(transaction_categories.category)
        and lower(coalesce(transaction_overrides.sub_category, '')) = lower(coalesce(transaction_categories.sub_category, ''))
        and transaction_categories.is_active

),

/* Mark the newest valid override for each target as the one in effect. */
overrides_with_current_flag as (

    select
        *,
        is_valid and row_number() over (
            partition by is_valid, override_scope, override_target_key
            order by created_at desc, entry_number desc, transaction_override_id desc
        ) = 1 as is_current
    from overrides_with_categories

)

select * from overrides_with_current_flag
