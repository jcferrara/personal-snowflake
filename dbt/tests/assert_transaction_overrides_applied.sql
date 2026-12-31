{{ config(severity = 'warn') }}

-- Every category override should change something. This warns about entries
-- whose category isn't on the list, or whose merchant or transaction doesn't
-- match any transaction, since both are otherwise silently ignored.

with

{{
    import_models(
        refs = [ref('int_transaction_overrides_resolved'), ref('int_transactions_classified')],
        ctes = ['transaction_overrides', 'transactions']
    )
}},

override_targets as (

    select transaction_id as override_target_key
    from transactions

    union

    select merchant_match_key as override_target_key
    from transactions

),

overrides_not_applied as (

    select transaction_overrides.*
    from transaction_overrides
    left join override_targets
        on transaction_overrides.override_target_key = override_targets.override_target_key
    where not transaction_overrides.is_valid
        or override_targets.override_target_key is null

)

select * from overrides_not_applied
