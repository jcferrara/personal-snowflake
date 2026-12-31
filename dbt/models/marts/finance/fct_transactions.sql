{{ config(materialized = 'table') }}

with

{{
    import_models(
        refs = [ref('int_transactions_categorized')],
        ctes = ['transactions']
    )
}},

/* Split each amount into its income statement measures. Bank data uses
   positive for money out; cash_flow_usd flips that. A refund lands in its
   expense category as a negative expense. */
transactions_with_measures as (

    select
        ---------- ids
        transaction_id,
        account_id,
        category_id,
        ---------- strings
        merchant_name,
        transaction_type,
        category_source,
        category_confidence,
        payment_channel,
        plaid_category_detailed,
        ---------- numerics
        -amount as cash_flow_usd,
        iff(transaction_type = 'income', -amount, 0) as income_usd,
        iff(transaction_type = 'expense', amount, 0) as expense_usd,
        iff(category_id = 'transfer_investments', amount, 0) as net_moved_to_investments_usd,
        ---------- booleans
        is_pending,
        is_review_needed,
        ---------- dates
        transaction_date,
        authorized_date,
        ---------- timestamps
        extracted_at
    from transactions

)

select * from transactions_with_measures
