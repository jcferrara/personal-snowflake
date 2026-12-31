"""CLI entrypoint: pull Plaid transaction/investment data into RAW.PLAID.

Usage:
    python -m plaid_extract.main                               # every item, every table
    python -m plaid_extract.main --only accounts,transactions
    python -m plaid_extract.main --since 2024-01-01             # override investment_transactions' date watermark

Every landed table is (NATURAL_KEY, RAW_DATA, EXTRACTED_AT, SOURCE_METHOD) and
upserts MERGE on NATURAL_KEY, so re-running is safe and idempotent. Each
linked item (institution) and table is wrapped independently, so one item's
failure never blocks another item, or another table for the same item.

Workflow logs in this repo are public, so default output never names an
institution or prints item ids, row counts, dates or tracebacks. Pass --debug
locally for those.
"""
from __future__ import annotations

import argparse
import logging
import sys
from datetime import date

from dotenv import load_dotenv

from . import collectors, items as items_mod, snowflake_writer, state
from .plaid_client import ItemLoginRequiredError, describe_error, get_client, is_no_investments_error

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("plaid_extract")

ALL_NAMES = ["accounts", "transactions", "investment_transactions", "holdings"]
INVESTMENT_NAMES = {"investment_transactions", "holdings"}


def run_accounts(conn, client, item) -> None:
    _, rows = collectors.accounts(client, item)[0]
    n = snowflake_writer.upsert(conn, "ACCOUNTS", rows)
    log.debug("%s ACCOUNTS: upserted %d rows", item.nickname, n)


def run_transactions(conn, client, item) -> None:
    cursor = state.get_cursor(conn, "transactions", item.item_id)
    table_rows, next_cursor = collectors.transactions_sync(client, item, cursor)
    _, rows = table_rows[0]
    n = snowflake_writer.upsert(conn, "TRANSACTIONS", rows)
    state.advance_cursor(conn, "transactions", item.item_id, next_cursor)
    log.debug("%s TRANSACTIONS: upserted %d rows, cursor advanced", item.nickname, n)


def run_investment_transactions(conn, client, item, since: date | None) -> None:
    start = since or state.get_date_watermark(conn, "investment_transactions", item.item_id)
    end = date.today()
    for table, rows in collectors.investment_transactions(client, item, start, end):
        n = snowflake_writer.upsert(conn, table, rows)
        log.debug("%s %s: upserted %d rows (window %s..%s)", item.nickname, table, n, start, end)
    state.advance_date_watermark(conn, "investment_transactions", item.item_id, end)


def run_holdings(conn, client, item) -> None:
    for table, rows in collectors.holdings(client, item):
        n = snowflake_writer.upsert(conn, table, rows)
        log.debug("%s %s: upserted %d rows", item.nickname, table, n)


def main() -> None:
    load_dotenv()
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "--only", help="comma-separated table names to run (default: all): " + ", ".join(ALL_NAMES)
    )
    parser.add_argument(
        "--since",
        help="ISO date (YYYY-MM-DD) overriding investment_transactions' date watermark for this run",
    )
    parser.add_argument(
        "--debug",
        action="store_true",
        help="log institution names, row counts and tracebacks; never use in CI (its logs are public)",
    )
    args = parser.parse_args()
    if args.debug:
        log.setLevel(logging.DEBUG)

    names = {n.strip() for n in args.only.split(",")} if args.only else set(ALL_NAMES)
    unknown = names - set(ALL_NAMES)
    if unknown:
        parser.error(f"unknown table(s): {', '.join(sorted(unknown))}")
    since = date.fromisoformat(args.since) if args.since else None

    client = get_client()
    plaid_items = items_mod.load_items()
    conn = snowflake_writer.connect()
    had_failure = False
    try:
        for index, item in enumerate(plaid_items, start=1):
            label = f"item {index}"
            log.info("=== %s ===", label)
            log.debug("%s is %s (item_id=%s)", label, item.nickname, item.item_id)
            for name in ALL_NAMES:
                if name not in names:
                    continue
                try:
                    if name == "accounts":
                        run_accounts(conn, client, item)
                    elif name == "transactions":
                        run_transactions(conn, client, item)
                    elif name == "investment_transactions":
                        run_investment_transactions(conn, client, item, since)
                    elif name == "holdings":
                        run_holdings(conn, client, item)
                    log.info("%s %s: done", label, name)
                except ItemLoginRequiredError:
                    log.error(
                        "%s: ITEM_LOGIN_REQUIRED — needs interactive Plaid Link "
                        "'update mode', which can't run in CI. Re-link locally with "
                        "`python -m plaid_extract.link_item` and refresh PLAID_ACCESS_TOKENS. "
                        "Skipping this item for the rest of the run.",
                        label,
                    )
                    had_failure = True
                    break  # no point trying this item's other tables once login is required
                except Exception as e:
                    if name in INVESTMENT_NAMES and is_no_investments_error(e):
                        log.warning(
                            "%s %s: no investment data for this item, skipping", label, name
                        )
                        continue
                    log.error("%s %s: failed (%s), continuing", label, name, describe_error(e))
                    log.debug("traceback", exc_info=True)
                    had_failure = True
    finally:
        conn.close()

    if had_failure:
        sys.exit(1)


if __name__ == "__main__":
    main()
