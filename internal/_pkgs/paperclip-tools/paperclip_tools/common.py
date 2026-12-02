from __future__ import annotations

import json
import os
import sqlite3
import sys
import urllib.request
from collections.abc import Callable
from pathlib import Path
from zoneinfo import ZoneInfo


def life_dir() -> Path:
    return Path(os.environ.get("PAPERCLIP_LIFE_DIR", "/var/lib/paperclip-life"))


def state_dir() -> Path:
    return Path(os.environ.get("PAPERCLIP_WATCH_STATE", "/var/lib/paperclip-watch"))


def timezone() -> ZoneInfo:
    return ZoneInfo(os.environ.get("TZ", "Asia/Shanghai"))


def db(path: Path) -> sqlite3.Connection:
    path.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(path)
    connection.row_factory = sqlite3.Row
    return connection


def require_hook(name: str) -> tuple[str, str]:
    prefix = f"PAPERCLIP_HOOK_{name.upper()}"
    url = os.environ.get(f"{prefix}_URL")
    secret = os.environ.get(f"{prefix}_SECRET")
    if not url or not secret:
        raise ValueError(f"{prefix}_URL and {prefix}_SECRET are required")
    return url, secret


def post_hook(name: str, payload: object, idempotency_key: str) -> None:
    url, secret = require_hook(name)
    request = urllib.request.Request(
        url,
        data=json.dumps(payload, ensure_ascii=False).encode(),
        headers={
            "Authorization": f"Bearer {secret}",
            "Content-Type": "application/json",
            "Idempotency-Key": idempotency_key,
        },
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        response.read()


def emit(value: object) -> None:
    print(json.dumps(value, ensure_ascii=False, default=str))


def run(main: Callable[[], None]) -> None:
    try:
        main()
    except Exception as error:
        print(str(error), file=sys.stderr)
        raise SystemExit(1) from error
