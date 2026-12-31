{{ config(materialized = 'table') }}

with

{{
    import_models(
        refs = [
            ref('fct_transactions'),
            ref('dim_accounts'),
            ref('dim_transaction_categories'),
            ref('dim_dates')
        ],
        ctes = ['transactions', 'accounts', 'transaction_categories', 'dates']
    )
}},

/* First day each account type has transactions. Income and card payments
   only show up once both the bank and card accounts have data. */
account_type_starts as (

    select
        accounts.account_type,
        min(transactions.transaction_date) as first_transaction_date
    from transactions
    inner join accounts
        on transactions.account_id = accounts.account_id
    group by 1

),

/* The range of months to report, and the first one all accounts cover. */
reporting_range as (

    select
        date_trunc('month', min(first_transaction_date)) as first_month,
        date_trunc('month', max(first_transaction_date)) as first_fully_covered_month
    from account_type_starts

),

/* One row per month from the first transaction to the current month. */
months as (

    select distinct
        dates.month_start_date as statement_month,
        dates.month_start_date >= reporting_range.first_fully_covered_month as is_fully_covered,
        dates.month_start_date < date_trunc('month', current_date) as is_month_complete
    from dates
    inner join reporting_range
        on dates.month_start_date >= reporting_range.first_month
        and dates.month_start_date <= date_trunc('month', current_date)

),

/* Monthly totals per category. */
category_months as (

    select
        date_trunc('month', transaction_date) as statement_month,
        category_id,
        sum(income_usd) as income_usd,
        sum(expense_usd) as expense_usd,
        sum(net_moved_to_investments_usd) as net_moved_to_investments_usd,
        count(*) as num_transactions
    from transactions
    group by 1, 2

),

/* Every category in every month, with zeros where nothing happened, so
   averages and month-over-month changes count the quiet months. */
category_months_filled as (

    select
        months.statement_month,
        transaction_categories.category_id,
        transaction_categories.transaction_type,
        transaction_categories.category,
        transaction_categories.sub_category,
        transaction_categories.sort_order,
        coalesce(category_months.income_usd, 0) as income_usd,
        coalesce(category_months.expense_usd, 0) as expense_usd,
        coalesce(category_months.net_moved_to_investments_usd, 0) as net_moved_to_investments_usd,
        coalesce(category_months.num_transactions, 0) as num_transactions
    from months
    cross join transaction_categories
    left join category_months
        on months.statement_month = category_months.statement_month
        and transaction_categories.category_id = category_months.category_id

),

/* Stack the statement's lines: sub-categories, categories, section totals,
   net income, and the memo line for investments. */
statement_lines as (

    select
        statement_month,
        transaction_type as statement_section,
        'sub_category' as line_level,
        category,
        sub_category,
        coalesce(sub_category, 'General ' || category) as line_item,
        sort_order,
        income_usd + expense_usd as amount_usd,
        num_transactions
    from category_months_filled
    where transaction_type in ('income', 'expense')

    union all

    select
        statement_month,
        transaction_type as statement_section,
        'category' as line_level,
        category,
        null as sub_category,
        category as line_item,
        min(sort_order) - 1 as sort_order,
        sum(income_usd + expense_usd) as amount_usd,
        sum(num_transactions) as num_transactions
    from category_months_filled
    where transaction_type = 'expense'
    group by 1, 2, 4

    union all

    select
        statement_month,
        transaction_type as statement_section,
        'total' as line_level,
        null as category,
        null as sub_category,
        iff(transaction_type = 'income', 'Total Income', 'Total Expenses') as line_item,
        iff(transaction_type = 'income', 90, 1990) as sort_order,
        sum(income_usd + expense_usd) as amount_usd,
        sum(num_transactions) as num_transactions
    from category_months_filled
    where transaction_type in ('income', 'expense')
    group by 1, 2

    union all

    select
        statement_month,
        'net_income' as statement_section,
        'total' as line_level,
        null as category,
        null as sub_category,
        'Net Income' as line_item,
        2000 as sort_order,
        sum(income_usd - expense_usd) as amount_usd,
        sum(num_transactions) as num_transactions
    from category_months_filled
    where transaction_type in ('income', 'expense')
    group by 1

    union all

    select
        statement_month,
        'memo' as statement_section,
        'total' as line_level,
        null as category,
        null as sub_category,
        'Net Moved to Investments' as line_item,
        2010 as sort_order,
        sum(net_moved_to_investments_usd) as amount_usd,
        sum(iff(category_id = 'transfer_investments', num_transactions, 0)) as num_transactions
    from category_months_filled
    group by 1

),

/* Compare each line with income, the prior month, and its recent average. */
statement_lines_with_comparisons as (

    select
        ---------- ids
        {{ dbt_utils.generate_surrogate_key([
            'statement_lines.statement_month',
            'statement_lines.line_level',
            'statement_lines.line_item'
        ]) }} as income_statement_line_id,
        ---------- strings
        statement_lines.statement_section,
        statement_lines.line_level,
        statement_lines.line_item,
        statement_lines.category,
        statement_lines.sub_category,
        ---------- numerics
        statement_lines.amount_usd,
        statement_lines.amount_usd / nullif(
            sum(iff(statement_lines.line_item = 'Total Income', statement_lines.amount_usd, 0)) over (
                partition by statement_lines.statement_month
            ),
            0
        ) as pct_of_income,
        lag(statement_lines.amount_usd) over (
            partition by statement_lines.line_level, statement_lines.line_item
            order by statement_lines.statement_month
        ) as prior_month_amount_usd,
        statement_lines.amount_usd - prior_month_amount_usd as change_from_prior_month_usd,
        avg(statement_lines.amount_usd) over (
            partition by statement_lines.line_level, statement_lines.line_item
            order by statement_lines.statement_month
            rows between 2 preceding and current row
        ) as trailing_3_month_average_usd,
        statement_lines.num_transactions,
        statement_lines.sort_order,
        ---------- booleans
        months.is_fully_covered,
        months.is_month_complete,
        ---------- dates
        statement_lines.statement_month
    from statement_lines
    inner join months
        on statement_lines.statement_month = months.statement_month

)

select * from statement_lines_with_comparisons
