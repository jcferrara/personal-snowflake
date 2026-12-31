# Income statement

Turns bank and card transactions into a monthly income statement. Each
transaction gets a category from the first of these that applies:

1. an override for that transaction
2. an override for its merchant
3. a rule in `int_transactions_classified` (transfers, card payments, income, checks, ...)
4. Claude, through `categorize_transactions.py`

| Model | Use it for |
| --- | --- |
| `fct_transactions` | every transaction with its category |
| `metrics_income_statement_monthly` | the monthly statement, with changes and averages |
| `sv_transactions` | questions in plain language, and the list to review |

## Running it

```
cd dbt
dbt build --select +int_transactions_classified --indirect-selection cautious
python scripts/categorize_transactions.py
dbt build --select int_transactions_classified+
```

The script needs `ANTHROPIC_API_KEY_INCOME_STATEMENT_CATEGORIZATION` in
`dbt/.env` (copy `.env.example`) or, for the daily workflow, in GitHub:

```
gh secret set ANTHROPIC_API_KEY_INCOME_STATEMENT_CATEGORIZATION
```

It sends Claude each new merchant's name, bank category, direction, median
amount and transaction count, once per merchant. Add `--dry-run` to see exactly
what would be sent.

## Changing the categories

Edit `seeds/transaction_categories.csv`. Add a row for a new category or
sub-category; set `is_active` to `false` to retire one. Then, to let Claude
reconsider merchants it has already placed:

```
dbt seed --select transaction_categories
python scripts/categorize_transactions.py --redo all --target prod
```

Merchants in a retired category are redone without `--redo`.

## Overriding a category

Add a file to the Drive folder that `extraction/google_drive` reads. Its name
doesn't matter; JSON, plain text and Google Docs all work.

```json
{"overrides": [
  {"merchant_name": "Corner Gym", "category": "Fitness", "sub_category": "Gym"},
  {"transaction_id": "abc123", "category": "Food & Drink", "sub_category": "Restaurants"}
]}
```

- `merchant_name` changes every past and future transaction from that merchant.
  Capitals, spaces and punctuation don't matter; the rest must match
  `fct_transactions.merchant_name`.
- `transaction_id` changes one transaction, and beats a merchant override.
- `category` and `sub_category` must be on the category list. Leave
  `sub_category` out for a category's catch-all.
- The newest file wins, so to change your mind, add another file. Deleting a
  file from Drive does not undo it.
- `assert_transaction_overrides_applied` warns about entries that did nothing.

Overrides apply on the next `dbt run` workflow, which runs every morning or on
demand from GitHub's Actions tab.

### Instructions for a Claude assistant

> Each morning, query the `sv_transactions` semantic view for transactions where
> `is_review_needed` is true, newest first. Show me the date, merchant, amount
> and current category, and suggest a category for each from the view's category
> list. Wait for my answers. Then create one new JSON file in my Drive folder
> "Personal Finance System > Override AI Categorization for Transactions", in the
> format above, with only the changes I confirmed. Use `transaction_id` for
> one-off changes, and `merchant_name` when I say it should always apply. Never edit or delete existing files.
