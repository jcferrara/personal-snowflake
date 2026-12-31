"""CLI entrypoint: land category override files into RAW.GOOGLE_DRIVE.

Usage:
    python -m google_drive.main                      # every file in the Drive folder
    python -m google_drive.main --file my_rules.json # one local file, no Google setup needed

Files are keyed by Drive file id and re-read on every run, so re-running is
safe. Workflow logs in this repo are public: default output never includes
file names, contents or counts. Pass --debug locally for those.
"""
from __future__ import annotations

import argparse
import logging
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

from dotenv import load_dotenv

from . import overrides, snowflake_writer

logging.basicConfig(level=logging.WARNING, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("google_drive")
log.setLevel(logging.INFO)

TABLE = "TRANSACTION_OVERRIDE_FILES"


def read_local_file(path: Path) -> list[dict]:
    created_at = datetime.now(timezone.utc).isoformat()
    row = overrides.build_row(f"local-{path.name}", path.name, created_at, path.read_text(), "local_file")
    if "unreadable_content" in row["raw_data"]:
        sys.exit(f"{path} is not a valid override file")
    return [row]


def read_drive_folder(folder_id: str) -> list[dict]:
    # imported here so --file works without the Google libraries
    from . import drive_client

    session = drive_client.get_session()
    return [
        overrides.build_row(
            file["id"], file["name"], file["createdTime"], drive_client.read_text(session, file), "drive_files_get"
        )
        for file in drive_client.list_files(session, folder_id)
    ]


def main() -> None:
    load_dotenv()
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--file", type=Path, help="land this local override file instead of reading Drive")
    parser.add_argument("--debug", action="store_true", help="log file names and counts; never use in CI")
    args = parser.parse_args()
    if args.debug:
        log.setLevel(logging.DEBUG)

    folder_id = os.environ.get("GOOGLE_DRIVE_OVERRIDES_FOLDER_ID")
    if not args.file and not (folder_id and os.environ.get("GOOGLE_SERVICE_ACCOUNT_KEY")):
        log.info("Google Drive isn't configured, skipping")
        return

    try:
        rows = read_local_file(args.file) if args.file else read_drive_folder(folder_id)
        num_unreadable = sum("unreadable_content" in row["raw_data"] for row in rows)
        if num_unreadable:
            log.warning("some override files couldn't be read as JSON; see RAW_DATA:unreadable_content")
        conn = snowflake_writer.connect()
        try:
            n = snowflake_writer.upsert(conn, TABLE, rows)
        finally:
            conn.close()
    except Exception as e:
        log.error("failed (%s)", type(e).__name__)
        log.debug("details", exc_info=True)
        sys.exit(1)
    log.debug("landed %d files (%d unreadable): %s", n, num_unreadable, [r["raw_data"]["file_name"] for r in rows])
    log.info("done")


if __name__ == "__main__":
    main()
