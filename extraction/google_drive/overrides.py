"""Read category override files and turn each one into a landed row.

An override file is a small JSON document:

    {"overrides": [
        {"merchant_name": "Corner Gym", "category": "Fitness", "sub_category": "Gym"},
        {"transaction_id": "abc123", "category": "Food & Drink", "sub_category": "Restaurants"}
    ]}

Whether the categories exist is checked in dbt, not here.
"""
from __future__ import annotations

import json
from typing import Any

# Google Docs swaps straight quotes for curly ones, which breaks JSON
_QUOTES = str.maketrans({"\u201c": '"', "\u201d": '"', "\ufeff": None, "\u00a0": " "})


def parse(text: str) -> list[dict[str, Any]]:
    """Return the file's override entries; ValueError if it isn't an override file."""
    text = text.translate(_QUOTES).strip()
    if text.startswith("```"):
        text = text.strip("`").removeprefix("json")
    data = json.loads(text)
    entries = data.get("overrides") if isinstance(data, dict) else data
    if not isinstance(entries, list) or not all(isinstance(entry, dict) for entry in entries):
        raise ValueError("expected a list of overrides")
    return entries


def build_row(file_id: str, file_name: str, created_at: str, text: str, source_method: str) -> dict[str, Any]:
    raw_data: dict[str, Any] = {"file_name": file_name, "created_at": created_at}
    try:
        raw_data["overrides"] = parse(text)
    except ValueError:
        # landed anyway, so a bad file is visible instead of silently missing
        raw_data["overrides"] = []
        raw_data["unreadable_content"] = text[:10_000]
    return {"natural_key": file_id, "raw_data": raw_data, "source_method": source_method}
