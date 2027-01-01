{{ config(materialized='semantic_view') }}

TABLES(
    transactions AS {{ ref('fct_transactions') }}
        PRIMARY KEY (transaction_id)
        WITH SYNONYMS = ('spending', 'purchases', 'expenses', 'income', 'cash flow')
        COMMENT = 'One row per bank or credit card transaction, with its income statement category.',
    categories AS {{ ref('dim_transaction_categories') }}
        PRIMARY KEY (category_id)
        WITH SYNONYMS = ('spending categories', 'expense categories', 'budget categories')
        COMMENT = 'Income statement categories and sub-categories.',
    accounts AS {{ ref('dim_accounts') }}
        PRIMARY KEY (account_id)
        COMMENT = 'Linked bank and credit card accounts.',
    dates AS {{ ref('dim_dates') }}
        PRIMARY KEY (date_day)
        COMMENT = 'Calendar dimension for the transaction date.'
)

RELATIONSHIPS(
    transactions_to_categories AS
        transactions (category_id) REFERENCES categories,
    transactions_to_accounts AS
        transactions (account_id) REFERENCES accounts,
    transactions_to_dates AS
        transactions (transaction_date) REFERENCES dates
)

DIMENSIONS(
    transactions.transaction_id AS transaction_id
        COMMENT = 'Transaction id. Use it in an override to re-categorize one transaction.',
    transactions.merchant_name AS merchant_name
        WITH SYNONYMS = ('merchant', 'store', 'vendor', 'payee', 'where')
        COMMENT = 'Merchant or payee. Use it, spelled exactly, in an override to re-categorize every transaction from a merchant.',
    transactions.category_source AS category_source
        WITH SYNONYMS = ('how it was categorized')
        COMMENT = 'What set the category: transaction_override, merchant_override, rule, claude, or uncategorized.',
    transactions.category_confidence AS category_confidence
        COMMENT = 'Claude''s confidence (high, medium, low) when category_source is claude; null otherwise.',
    transactions.is_review_needed AS is_review_needed
        WITH SYNONYMS = ('needs review', 'unsure', 'to review')
        COMMENT = 'True when the category is a guess worth checking, such as payment app transfers, checks, possible reimbursements, and low-confidence choices. Clears once overridden.',
    transactions.is_pending AS is_pending
        COMMENT = 'True until the transaction posts; its amount can still change.',
    categories.transaction_type AS transaction_type
        WITH SYNONYMS = ('income or expense', 'type')
        COMMENT = 'income, expense, or transfer. Transfers are excluded from income_usd and expense_usd.',
    categories.category AS category
        WITH SYNONYMS = ('spending category', 'expense category')
        COMMENT = 'Top-level category, e.g. Food & Drink.',
    categories.sub_category AS sub_category
        WITH SYNONYMS = ('subcategory')
        COMMENT = 'Sub-category, e.g. Groceries. Null when nothing more specific fits.',
    accounts.account_name AS account_name
        WITH SYNONYMS = ('account', 'card')
        COMMENT = 'Account the transaction posted to.',
    accounts.account_type AS account_type
        COMMENT = 'depository (checking and savings) or credit.',
    dates.date_day AS date_day
        WITH SYNONYMS = ('date', 'day', 'transaction date')
        COMMENT = 'Date the transaction posted.',
    dates.calendar_month AS dates.month_start_date
        WITH SYNONYMS = ('month', 'statement month')
        COMMENT = 'First day of the month the transaction posted.',
    dates.calendar_year AS dates.year_number
        WITH SYNONYMS = ('year')
        COMMENT = 'Year the transaction posted.'
)

METRICS(
    transactions.income_usd AS SUM(transactions.income_usd)
        WITH SYNONYMS = ('income', 'earnings', 'money in', 'take-home pay')
        COMMENT = 'Income received: take-home pay, interest, tax refunds and other income. Excludes transfers and refunds.',
    transactions.expense_usd AS SUM(transactions.expense_usd)
        WITH SYNONYMS = ('spending', 'expenses', 'spend', 'money spent', 'cost')
        COMMENT = 'Spending net of refunds. Excludes credit card payments, transfers between your accounts, and money moved to investments.',
    transactions.net_income_usd AS transactions.income_usd - transactions.expense_usd
        WITH SYNONYMS = ('net income', 'savings', 'surplus', 'money left over')
        COMMENT = 'income_usd minus expense_usd.',
    transactions.savings_rate AS (transactions.income_usd - transactions.expense_usd) / NULLIF(transactions.income_usd, 0)
        WITH SYNONYMS = ('savings rate', 'percent saved')
        COMMENT = 'Share of take-home income not spent. Null when there is no income.',
    transactions.net_moved_to_investments_usd AS SUM(transactions.net_moved_to_investments_usd)
        WITH SYNONYMS = ('invested', 'investment contributions', 'money invested')
        COMMENT = 'Money sent to investment accounts minus money brought back. Negative when more came back.',
    transactions.cash_flow_usd AS SUM(transactions.cash_flow_usd)
        WITH SYNONYMS = ('cash flow', 'change in balance')
        COMMENT = 'All money in minus all money out, transfers included. Only meaningful for a single account.',
    transactions.num_transactions AS COUNT(transactions.transaction_id)
        WITH SYNONYMS = ('number of transactions', 'transaction count')
        COMMENT = 'Number of transactions.'
)

COMMENT = 'Personal income and spending from linked bank and credit card accounts. Use for "how much did I spend on restaurants in October", "what is my savings rate this year", "which transactions need review". Bank data starts later than card data, so months before the first income have spending only: check that income_usd is above zero before using net_income_usd or savings_rate. Month-over-month changes and averages are in metrics_income_statement_monthly.'
