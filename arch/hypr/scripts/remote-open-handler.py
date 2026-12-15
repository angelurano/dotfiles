#!/usr/bin/env python3
"""Socket-activated handler bridging SSH RemoteForward URL open requests to local xdg-open."""

from __future__ import annotations

import subprocess
import sys
from urllib.parse import urlparse

MAX_BYTES = 4096


def is_allowed_url(url: str) -> bool:
    if not url or any(ord(c) <= 32 or ord(c) == 127 for c in url):
        return False
    parsed = urlparse(url)
    return parsed.scheme in ("http", "https") and bool(parsed.netloc)


def reply(msg: bytes) -> None:
    sys.stdout.buffer.write(msg)
    sys.stdout.buffer.flush()


def main() -> int:
    raw = sys.stdin.buffer.readline(MAX_BYTES + 1)
    if not raw:
        return 1
    if len(raw) > MAX_BYTES:
        reply(b"ERR url too long\n")
        return 1

    try:
        url = raw.decode("utf-8").strip()
    except UnicodeDecodeError:
        url = ""

    if not is_allowed_url(url):
        reply(b"ERR invalid url\n")
        return 1

    try:
        subprocess.Popen(
            ["xdg-open", url],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            start_new_session=True,
        )
    except OSError:
        reply(b"ERR open failed\n")
        return 1

    reply(b"OK\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
