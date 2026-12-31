---
name: public_repo_privacy
description: Use before writing anything that becomes public on GitHub — commits, branch names, PR titles and descriptions, issues, comments, code, docs, seeds — and whenever adding or changing a GitHub Actions workflow or a script's logging. Keeps personal and financial details out of this public repo and its public workflow logs.
---

# Public Repo Privacy

This repo and its GitHub Actions logs are public, and its data is one person's
finances, health and accounts. Anything pushed or logged should tell a stranger how
the code works and nothing about the person. Assume it is permanent: edits and
deletions don't remove copies, forks or git history.

## Never publish

- **Credentials:** keys, tokens, passwords, private key files, `.env` contents.
- **Identity:** names, personal email addresses, phone numbers, home or work
  addresses, employer.
- **Accounts:** which banks, brokerages or cards are linked; account names, numbers
  or last digits; provider ids (account, item, transaction, Drive file or folder,
  cloud project, service account address).
- **Financial data:** balances, income, rent, spending, savings rate, holdings,
  merchants, individual transactions.
- **Health and activity data:** measurements, workouts, locations.
- **Real results of any kind:** totals, row counts, date ranges, sample rows, query
  output, screenshots, dashboards.

Public knowledge is fine: a generic list of brokerages, a made-up merchant, S&P 500
tickers. What matters is whether it reveals something about this person. If unsure,
leave it out and ask.

## Commits, PRs, issues and comments

- Describe the code change, not the data that prompted it.
- Report testing as pass or fail: "totals match the source", not the totals.
- For a bug's root cause, describe the kind of record that broke, not the record.
- Give the real figures to the user in chat instead.

| Instead of | Write |
| --- | --- |
| "Reconciled 1,234 transactions totaling $5,678" | "Transaction counts and totals match the source" |
| "Fix rent checks to <landlord> showing as Other" | "Let overrides categorize checks" |
| "Link <bank name>" | "Support bank and card accounts" |

## Code, docs and seeds

- Use invented examples ("Corner Gym", `abc123`).
- Keep rules about specific people, merchants or amounts in private data, such as
  category overrides, not in SQL, seeds or comments.
- Put config values in `.env` or GitHub secrets. `.env.example` has names only.

## Workflow logs

- By default, scripts log only progress and error types. Names, ids, counts, response
  bodies and tracebacks go behind `--debug`, which never runs in CI.
- Keep `DBT_LOG_LEVEL: warn` on dbt steps; dbt's normal output lists row counts.
- Never print data in a workflow: no `dbt show`, `select` output, or `set -x`.
- Pass secrets through `env:`, and don't echo them, even masked or partly.
- Don't upload artifacts that contain data, compiled results or logs.
- Workflow inputs are public too, so don't put private values in them.

## Before pushing or posting

1. Read the full diff, including new files, and the exact commit message or PR text.
2. Search both for names, emails, institutions, merchants, amounts and ids.
3. For a new or changed workflow, read its first run's log.

If something private is already public, stop and tell the user what and where. Don't
repeat the value, and don't rewrite history or delete logs without their approval. An
exposed credential must be replaced; deleting it is not enough.
