{{
    config(
        materialized = 'table',
        post_hook = "revoke select on table {{ this }} from role claude_reader"
    )
}}

with

{{
    import_models(
        refs = [ref('stg_plaid__accounts')],
        ctes = ['accounts']
    )
}},

/* Every linked account with its latest balance. */
accounts_renamed as (

    select
        ---------- ids
        account_id,
        ---------- strings
        account_name,
        official_account_name,
        account_mask,
        account_type,
        account_subtype,
        ---------- numerics
        current_balance as current_balance_usd,
        available_balance as available_balance_usd,
        credit_limit as credit_limit_usd,
        ---------- timestamps
        extracted_at as balance_updated_at
    from accounts

)

select * from accounts_renamed
