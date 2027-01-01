{% snapshot plaid_position_quantities_snapshot %}

{{
    config(
        unique_key = 'ticker_symbol',
        strategy = 'check',
        check_cols = ['plaid_quantity'],
        hard_deletes = 'invalidate'
    )
}}

with

{{
    import_models(
        refs = [
            ref('stg_plaid__holdings'),
            ref('stg_plaid__securities')
        ],
        ctes = ['plaid_holdings', 'plaid_securities']
    )
}},

/* Keep only rows from each item's latest extract. The extractor never deletes,
   so a fully sold position keeps its last quantity in RAW. */
current_holdings as (

    select
        security_id,
        quantity
    from plaid_holdings
    qualify extracted_at = max(extracted_at) over (partition by item_id)

),

/* Total shares per ticker. Cash and ticker-less escrow rows are left out
   because they have no lots to compare with. */
position_quantities as (

    select
        plaid_securities.ticker_symbol,
        sum(current_holdings.quantity) as plaid_quantity
    from current_holdings
    inner join plaid_securities
        on current_holdings.security_id = plaid_securities.security_id
    where plaid_securities.ticker_symbol is not null
        and coalesce(plaid_securities.security_type, '') <> 'cash'
        and not coalesce(plaid_securities.is_cash_equivalent, false)
    group by 1

)

select * from position_quantities

{% endsnapshot %}
