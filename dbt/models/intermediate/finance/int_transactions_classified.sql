{{ config(materialized = 'view') }}

with

{{
    import_models(
        refs = [
            ref('stg_plaid__transactions'),
            ref('stg_plaid__accounts'),
            ref('investment_institutions')
        ],
        ctes = ['transactions', 'accounts', 'investment_institutions']
    )
}},

/* Drop transactions Plaid removed and add the account type. */
current_transactions as (

    select
        transactions.*,
        accounts.account_type
    from transactions
    inner join accounts
        on transactions.account_id = accounts.account_id
    where not transactions.is_removed

),

/* Give every transaction a readable merchant name. When Plaid has none, use
   the bank description without its prefix, ID numbers, and the trailing
   fields that can hold the account owner's name. */
transactions_with_merchant_names as (

    select
        *,
        case
            when merchant_name is not null then merchant_name
            when transaction_name ilike 'draft #%' then 'Check'
            else coalesce(
                nullif(trim(regexp_replace(
                    regexp_replace(
                        regexp_replace(
                            transaction_name,
                            '( /)? *(TYPE:|CO:|NAME:|ID:|DATA:|%%| Date [0-9]| [0-9.]+%| Personal Branch).*$',
                            ''
                        ),
                        '^(Withdrawal|Deposit)( (Debit Card|Bill Payment|Home Banking))?( */)? *',
                        ''
                    ),
                    '#?[0-9]{4,}',
                    ''
                ), ' /'), ''),
                'Unknown'
            )
        end as resolved_merchant_name
    from current_transactions

),

/* Find the bank-side card payments that show up as a payment received on a
   linked card for the same amount within 10 days. */
matched_card_payments as (

    select distinct bank_payments.transaction_id
    from current_transactions as bank_payments
    inner join current_transactions as card_payments
        on bank_payments.amount = -card_payments.amount
        and abs(datediff('day', bank_payments.transaction_date, card_payments.transaction_date)) <= 10
    where bank_payments.account_type = 'depository'
        and bank_payments.category_detailed = 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT'
        and card_payments.account_type = 'credit'
        and card_payments.category_detailed = 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT'

),

/* Find transactions that name a brokerage or crypto exchange. */
investment_transactions as (

    select distinct transactions_with_merchant_names.transaction_id
    from transactions_with_merchant_names
    inner join investment_institutions
        on contains(lower(transactions_with_merchant_names.transaction_name), investment_institutions.name_pattern)
    where transactions_with_merchant_names.account_type = 'depository'
        -- a brokerage's subscription fee is a cost, not money invested
        and transactions_with_merchant_names.category_primary <> 'BANK_FEES'

),

/* Assign a category wherever the bank data alone is enough. Everything left
   null goes to Claude. */
transactions_with_rules as (

    select
        transactions_with_merchant_names.*,
        case
            when investment_transactions.transaction_id is not null then 'transfer_investments'
            when transactions_with_merchant_names.category_detailed in (
                'TRANSFER_IN_INVESTMENT_AND_RETIREMENT_FUNDS',
                'TRANSFER_OUT_INVESTMENT_AND_RETIREMENT_FUNDS',
                'TRANSFER_IN_CRYPTO',
                'TRANSFER_OUT_CRYPTO'
            ) then 'transfer_investments'
            when transactions_with_merchant_names.category_detailed in (
                'TRANSFER_IN_ACCOUNT_TRANSFER',
                'TRANSFER_OUT_ACCOUNT_TRANSFER',
                'TRANSFER_IN_SAVINGS',
                'TRANSFER_OUT_SAVINGS'
            ) then 'transfer_internal'
            when transactions_with_merchant_names.category_detailed = 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT'
                then case
                    when transactions_with_merchant_names.account_type = 'credit'
                        or matched_card_payments.transaction_id is not null
                        -- the card side can take a few days to appear
                        or transactions_with_merchant_names.transaction_date >= dateadd('day', -10, current_date)
                        then 'transfer_credit_card_payment'
                    -- the card isn't linked, so this payment is the only record of the spending
                    else 'other'
                end
            when transactions_with_merchant_names.category_detailed in ('INCOME_SALARY', 'INCOME_WAGES')
                then 'income_salary'
            when transactions_with_merchant_names.category_detailed in ('INCOME_DIVIDENDS', 'INCOME_INTEREST_EARNED')
                then 'income_interest'
            when transactions_with_merchant_names.category_detailed = 'INCOME_TAX_REFUND'
                then 'income_tax_refund'
            when transactions_with_merchant_names.category_primary = 'INCOME' then 'income_other'
            when transactions_with_merchant_names.category_detailed = 'TRANSFER_IN_DEPOSIT' then 'income_other'
            -- payment apps and checks don't say what the money was for
            when transactions_with_merchant_names.category_detailed in (
                'TRANSFER_IN_TRANSFER_IN_FROM_APPS',
                'TRANSFER_OUT_TRANSFER_OUT_FROM_APPS',
                'TRANSFER_OUT_WITHDRAWAL'
            ) then 'other'
            when transactions_with_merchant_names.category_detailed = 'LOAN_PAYMENTS_CAR_PAYMENT'
                then 'transportation_car'
            when transactions_with_merchant_names.category_primary = 'BANK_FEES'
                -- balance adjustments the card issuer makes, which offset its fees
                or (
                    transactions_with_merchant_names.account_type = 'credit'
                    and transactions_with_merchant_names.category_primary = 'TRANSFER_IN'
                )
                or transactions_with_merchant_names.category_detailed = 'GOVERNMENT_AND_NON_PROFIT_TAX_PAYMENT'
                then 'administrative_expenses'
        end as rule_category_id
    from transactions_with_merchant_names
    left join matched_card_payments
        on transactions_with_merchant_names.transaction_id = matched_card_payments.transaction_id
    left join investment_transactions
        on transactions_with_merchant_names.transaction_id = investment_transactions.transaction_id

),

/* Add the keys that link a transaction to Claude's choices and to
   merchant-wide overrides. */
classified as (

    select
        ---------- ids
        transaction_id,
        account_id,
        {{ dbt_utils.generate_surrogate_key([
            'lower(resolved_merchant_name)', 'category_detailed', 'sign(amount)'
        ]) }} as categorization_key,
        rule_category_id,
        ---------- strings
        account_type,
        transaction_name,
        resolved_merchant_name as merchant_name,
        regexp_replace(lower(resolved_merchant_name), '[^a-z0-9]', '') as merchant_match_key,
        category_primary as plaid_category_primary,
        category_detailed as plaid_category_detailed,
        payment_channel,
        ---------- numerics
        amount,
        ---------- booleans
        is_pending,
        rule_category_id is null as is_claude_needed,
        ---------- dates
        transaction_date,
        authorized_date,
        ---------- timestamps
        extracted_at
    from transactions_with_rules

)

select * from classified
