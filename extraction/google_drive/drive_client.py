"""Read-only access to one Google Drive folder, using a service account.

The service account can only see folders that were shared with it, and the
drive.readonly scope means it can't change anything even there.
"""
from __future__ import annotations

import json
import os
from typing import Any

from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account

FILES_URL = "https://www.googleapis.com/drive/v3/files"
SCOPES = ["https://www.googleapis.com/auth/drive.readonly"]
GOOGLE_DOC = "application/vnd.google-apps.document"
READABLE_TYPES = {GOOGLE_DOC, "application/json", "text/plain", "text/markdown"}
MAX_FILE_BYTES = 1_000_000
TIMEOUT_SECONDS = 30


def get_session() -> AuthorizedSession:
    """GOOGLE_SERVICE_ACCOUNT_KEY is a path to the key file, or its JSON content (CI)."""
    key = os.environ["GOOGLE_SERVICE_ACCOUNT_KEY"].strip()
    if key.startswith("{"):
        credentials = service_account.Credentials.from_service_account_info(json.loads(key), scopes=SCOPES)
    else:
        credentials = service_account.Credentials.from_service_account_file(os.path.expanduser(key), scopes=SCOPES)
    return AuthorizedSession(credentials)


def list_files(session: AuthorizedSession, folder_id: str) -> list[dict[str, Any]]:
    files: list[dict[str, Any]] = []
    page_token = None
    while True:
        response = session.get(
            FILES_URL,
            params={
                "q": f"'{folder_id}' in parents and trashed = false",
                "fields": "nextPageToken, files(id, name, mimeType, createdTime, size)",
                "orderBy": "createdTime",
                "pageSize": 1000,
                "pageToken": page_token,
            },
            timeout=TIMEOUT_SECONDS,
        )
        response.raise_for_status()
        body = response.json()
        files.extend(body["files"])
        page_token = body.get("nextPageToken")
        if not page_token:
            break
    return [f for f in files if f["mimeType"] in READABLE_TYPES and int(f.get("size", 0)) <= MAX_FILE_BYTES]


def read_text(session: AuthorizedSession, file: dict[str, Any]) -> str:
    if file["mimeType"] == GOOGLE_DOC:
        response = session.get(
            f"{FILES_URL}/{file['id']}/export", params={"mimeType": "text/plain"}, timeout=TIMEOUT_SECONDS
        )
    else:
        response = session.get(f"{FILES_URL}/{file['id']}", params={"alt": "media"}, timeout=TIMEOUT_SECONDS)
    response.raise_for_status()
    return response.content.decode("utf-8")
