"""CLI entrypoint: pull a sample of NBA stats from stats.nba.com into RAW.NBA.

Usage:
    python -m nba.main                                  # default seasons, every table
    python -m nba.main --seasons 2024-25,2025-26        # specific seasons
    python -m nba.main --only teams,players             # a subset of tables

Every landed table is (NATURAL_KEY, RAW_DATA, EXTRACTED_AT, SOURCE_METHOD) and
upserts MERGE on NATURAL_KEY. There's no watermark: each run re-pulls whole
seasons (one HTTP call per season per table), which is cheap and lets
stats.nba.com's late stat corrections overwrite earlier rows.
"""
from __future__ import annotations

import argparse
import logging
import re
import sys
import time

from dotenv import load_dotenv

from . import collectors, snowflake_writer

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("nba")

ALL_NAMES = ["teams", "players", "player_game_logs", "team_game_logs"]
SEASON_TABLES = {
    "player_game_logs": collectors.player_game_logs,
    "team_game_logs": collectors.team_game_logs,
}

# The sample: the last complete regular season plus the one in progress.
DEFAULT_SEASONS = ["2025-26", "2026-27"]
CALL_PAUSE_SECONDS = 2  # stats.nba.com throttles rapid-fire requests


def _is_valid_season(season: str) -> bool:
    """'2025-26' style: a start year and the next year's last two digits.
    stats.nba.com silently returns no rows for a malformed label."""
    m = re.fullmatch(r"(\d{4})-(\d{2})", season)
    return bool(m) and (int(m.group(1)) + 1) % 100 == int(m.group(2))


def main() -> None:
    load_dotenv()
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "--only", help="comma-separated table names to run (default: all): " + ", ".join(ALL_NAMES)
    )
    parser.add_argument(
        "--seasons",
        help="comma-separated seasons like 2025-26 (default: " + ",".join(DEFAULT_SEASONS) + ")",
    )
    args = parser.parse_args()

    names = {n.strip() for n in args.only.split(",")} if args.only else set(ALL_NAMES)
    unknown = names - set(ALL_NAMES)
    if unknown:
        parser.error(f"unknown table(s): {', '.join(sorted(unknown))}")
    seasons = [s.strip() for s in args.seasons.split(",")] if args.seasons else DEFAULT_SEASONS
    bad = [s for s in seasons if not _is_valid_season(s)]
    if bad:
        parser.error(f"invalid season(s) {', '.join(bad)}: use YYYY-YY, e.g. 2025-26")
    # Chronological, so seasons[-1] (used for players' current team) is the latest.
    seasons = sorted(set(seasons))

    # (table, log label, zero-arg fetch) in run order; each wrapped independently so one
    # failed stats.nba.com call never blocks the rest.
    jobs = []
    if "teams" in names:
        jobs.append(("TEAMS", "TEAMS", collectors.teams))
    if "players" in names:
        jobs.append(("PLAYERS", "PLAYERS", lambda: collectors.players(seasons[-1])))
    for name, fn in SEASON_TABLES.items():
        if name in names:
            for season in seasons:
                table = name.upper()
                jobs.append((table, f"{table} {season}", lambda fn=fn, season=season: fn(season)))

    conn = snowflake_writer.connect()
    had_failure = False
    try:
        for i, (table, label, fetch) in enumerate(jobs):
            try:
                n = snowflake_writer.upsert(conn, table, fetch())
                log.info("%s: upserted %d rows", label, n)
            except Exception:
                log.exception("%s: failed, continuing", label)
                had_failure = True
            if i + 1 < len(jobs):
                time.sleep(CALL_PAUSE_SECONDS)
    finally:
        conn.close()

    if had_failure:
        sys.exit(1)


if __name__ == "__main__":
    main()
