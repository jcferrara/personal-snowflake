-- Today's share count per ticker, rebuilt from transaction history (manual
-- file before the Plaid cutover, Plaid transactions after), must match the
-- holdings Plaid reports. Plaid updates holdings the same day but can list
-- the trade more than a week later, so the modeled count may also match any
-- count Plaid reported in the last 14 days. A failure means the modeled count
-- is wrong, or a position change never arrived as a transaction: e.g. a Plaid
-- in-kind transfer or split arriving as category 'other'.

{% set late_trade_days = 14 %}

with

{{
    import_models(
        refs = [
            ref('fct_investment_lot_daily_values'),
            ref('plaid_position_quantities_snapshot')
        ],
        ctes = ['lot_daily_values', 'plaid_position_quantities']
    )
}},

modeled_positions as (

    select
        ticker_symbol,
        sum(quantity_open) as modeled_quantity
    from lot_daily_values
    where date_day = current_date
    group by 1

),

current_plaid_positions as (

    select
        ticker_symbol,
        plaid_quantity
    from plaid_position_quantities
    where dbt_valid_to is null

),

/* Every share count that was current at some point in the allowed window. */
recent_plaid_quantities as (

    select
        ticker_symbol,
        plaid_quantity
    from plaid_position_quantities
    where dbt_valid_to is null
        or dbt_valid_to >= dateadd('day', -{{ late_trade_days }}, sysdate())

),

/* A ticker first recorded inside the window has no earlier count to match,
   either because it is a new position or because the history just began. */
newly_recorded_tickers as (

    select ticker_symbol
    from plaid_position_quantities
    group by 1
    having min(dbt_valid_from) >= dateadd('day', -{{ late_trade_days }}, sysdate())

),

positions_compared as (

    select
        coalesce(modeled_positions.ticker_symbol, current_plaid_positions.ticker_symbol) as ticker_symbol,
        coalesce(modeled_positions.modeled_quantity, 0) as modeled_quantity,
        coalesce(current_plaid_positions.plaid_quantity, 0) as plaid_quantity
    from modeled_positions
    full outer join current_plaid_positions
        on modeled_positions.ticker_symbol = current_plaid_positions.ticker_symbol

)

select positions_compared.*
from positions_compared
left join recent_plaid_quantities
    on positions_compared.ticker_symbol = recent_plaid_quantities.ticker_symbol
    -- small tolerance for float drift in split-adjusted quantities
    and abs(positions_compared.modeled_quantity - recent_plaid_quantities.plaid_quantity) <= 0.0001
left join newly_recorded_tickers
    on positions_compared.ticker_symbol = newly_recorded_tickers.ticker_symbol
where abs(positions_compared.modeled_quantity - positions_compared.plaid_quantity) > 0.0001
    and recent_plaid_quantities.ticker_symbol is null
    and newly_recorded_tickers.ticker_symbol is null
