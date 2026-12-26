"""Collectors: turn nba_api responses into landed rows.

Each returns rows shaped {natural_key, raw_data, source_method} for
snowflake_writer.upsert. Column names are lower-cased but otherwise kept
exactly as stats.nba.com returns them — renaming is a dbt staging concern.

Data source: stats.nba.com via the unofficial `nba_api` package (no API key).
stats.nba.com throttles aggressively and often blocks cloud/datacenter IPs, so
this runs from a home machine like the other extractors; the hosted API reads
Snowflake, never stats.nba.com.
"""
from __future__ import annotations

import logging
import math
from typing import Any

import pandas as pd
from nba_api.stats.endpoints import commonallplayers, leaguegamelog
from nba_api.stats.static import teams as static_teams

log = logging.getLogger("nba")

TIMEOUT_SECONDS = 60
SEASON_TYPE = "Regular Season"


def _records(df: pd.DataFrame) -> list[dict[str, Any]]:
    """DataFrame -> list of dicts with lower-cased keys and NaN -> None."""
    out = []
    for rec in df.to_dict("records"):
        out.append(
            {
                k.lower(): (None if isinstance(v, float) and math.isnan(v) else v)
                for k, v in rec.items()
            }
        )
    return out


def teams() -> list[dict[str, Any]]:
    """The 30 franchises, from nba_api's bundled static list (no HTTP call)."""
    return [
        {"natural_key": str(t["id"]), "raw_data": t, "source_method": "nba_api_static_teams"}
        for t in static_teams.get_teams()
    ]


def players(season: str) -> list[dict[str, Any]]:
    """Every player in league history (one call, ~5k rows), with current team
    as of `season`. The full registry rather than current-season-only, because
    the current-season filter on this endpoint is unreliable and game logs
    can reference players who have since left the league."""
    df = commonallplayers.CommonAllPlayers(
        season=season, is_only_current_season=0, timeout=TIMEOUT_SECONDS
    ).get_data_frames()[0]
    return [
        {"natural_key": str(r["person_id"]), "raw_data": r, "source_method": "nba_api_commonallplayers"}
        for r in _records(df)
    ]


def _game_logs(season: str, kind: str) -> list[dict[str, Any]]:
    """kind: 'P' (one row per player per game) or 'T' (one row per team per game)."""
    df = leaguegamelog.LeagueGameLog(
        season=season,
        season_type_all_star=SEASON_TYPE,
        player_or_team_abbreviation=kind,
        timeout=TIMEOUT_SECONDS,
    ).get_data_frames()[0]
    id_col = "player_id" if kind == "P" else "team_id"
    rows = []
    for r in _records(df):
        r["season"] = season  # SEASON_ID is the encoded "22025"; keep the readable label too
        r["season_type"] = SEASON_TYPE
        rows.append(
            {
                "natural_key": f"{r[id_col]}-{r['game_id']}",
                "raw_data": r,
                "source_method": "nba_api_leaguegamelog",
            }
        )
    return rows


def player_game_logs(season: str) -> list[dict[str, Any]]:
    return _game_logs(season, "P")


def team_game_logs(season: str) -> list[dict[str, Any]]:
    return _game_logs(season, "T")
