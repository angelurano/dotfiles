#!/usr/bin/env python3
"""Socket-activated handler that bridges SSH RemoteForward SUDO_ASKPASS to local YoRHa Rofi."""

import os
import re
import subprocess
import sys


def sanitize(text: str, max_len: int = 160) -> str:
    cleaned = re.sub(r"[\x00-\x1f\x7f]", " ", text).strip()
    return cleaned[:max_len]


def main() -> int:
    raw = sys.stdin.readline(512)
    if not raw:
        return 1

    if "\t" in raw:
        host, prompt = raw.split("\t", 1)
    else:
        host, prompt = "remote", raw

    host = sanitize(host, 48) or "remote"
    prompt = sanitize(prompt, 180) or f"[sudo] password on {host}:"

    script = os.path.expanduser("~/.config/hypr/scripts/yorha-askpass.sh")
    env = os.environ.copy()
    env.pop("SSH_CONNECTION", None)
    env["ASKPASS_REMOTE_HOST"] = host
    env["ASKPASS_ALLOW_LOCAL"] = "1"

    try:
        res = subprocess.run(
            [script, prompt],
            env=env,
            capture_output=True,
            text=True,
            timeout=115,
        )
    except Exception:
        return 1

    if res.returncode != 0 or not res.stdout:
        return 1

    pw = res.stdout.splitlines()[0]
    if not pw:
        return 1

    sys.stdout.write(pw + "\n")
    sys.stdout.flush()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
