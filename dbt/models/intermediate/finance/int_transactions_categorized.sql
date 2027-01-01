{{ config(materialized = 'view') }}

with

{{
    import_models(
        refs = [
            ref('int_transactions_classified'),
            ref('int_transaction_overrides_resolved'),
            ref('stg_transaction_categorizer__merchant_categories'),
            ref('transaction_categories')
        ],
        ctes = [
            'transactions',
            'transaction_overrides',
            'claude_categories',
            'transaction_categories'
        ]
    )
}},

/* Overrides in effect for a single transaction. */
transaction_level_overrides as (

    select *
    from transaction_overrides
    where is_current and override_scope = 'transaction'

),

/* Overrides in effect for every transaction from a merchant. */
merchant_level_overrides as (

    select *
    from transaction_overrides
    where is_current and override_scope = 'merchant'

),

/* Pick one category per transaction. An override for the transaction wins,
   then one for the merchant, then the rules, then Claude. */
transactions_with_category as (

    select
        transactions.*,
        coalesce(
            transaction_level_overrides.category_id,
            merchant_level_overrides.category_id,
            transactions.rule_category_id,
            claude_categories.category_id,
            -- money into a bank account is income; on a card it's a refund
            iff(transactions.amount < 0 and transactions.account_type = 'depository', 'income_other', 'other')
        ) as category_id,
        case
            when transaction_level_overrides.category_id is not null then 'transaction_override'
            when merchant_level_overrides.category_id is not null then 'merchant_override'
            when transactions.rule_category_id is not null then 'rule'
            when claude_categories.category_id is not null then 'claude'
            else 'uncategorized'
        end as category_source,
        iff(category_source = 'claude', claude_categories.category_confidence, null) as category_confidence
    from transactions
    left join transaction_level_overrides
        on transactions.transaction_id = transaction_level_overrides.override_target_key
    left join merchant_level_overrides
        on transactions.merchant_match_key = merchant_level_overrides.override_target_key
    left join claude_categories
        on transactions.categorization_key = claude_categories.categorization_key

),

/* Add the income statement section and flag what's worth a second look. */
categorized as (

    select
        transactions_with_category.*,
        transaction_categories.transaction_type,
        case
            when transactions_with_category.category_source in ('transaction_override', 'merchant_override') then false
            when transactions_with_category.category_source = 'uncategorized' then true
            when transactions_with_category.category_source = 'claude'
                then transactions_with_category.category_confidence = 'low'
                    or transactions_with_category.category_id = 'other'
                    -- a bank deposit may be a reimbursement, and only the owner knows for what
                    or (
                        transactions_with_category.amount < 0
                        and transactions_with_category.account_type = 'depository'
                    )
            else transactions_with_category.category_id in ('other', 'income_other')
        end as is_review_needed
    from transactions_with_category
    inner join transaction_categories
        on transactions_with_category.category_id = transaction_categories.category_id

)

select * from categorized
