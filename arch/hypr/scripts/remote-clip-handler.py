#!/usr/bin/env python3
"""Socket-activated handler bridging SSH RemoteForward clipboard to local Wayland wl-copy/wl-paste."""

import subprocess
import sys

MAX_BYTES = 10 * 1024 * 1024  # 10 MiB safety cap


def main() -> int:
    header = sys.stdin.buffer.readline(32)
    if not header:
        return 1

    cmd = header.strip()
    if cmd == b"COPY":
        payload = sys.stdin.buffer.read(MAX_BYTES)
        # Redirect stdout/stderr to DEVNULL so wl-copy's forked Wayland daemon does not hold the socket open
        proc = subprocess.Popen(
            ["wl-copy"],
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        assert proc.stdin is not None
        try:
            proc.stdin.write(payload)
            proc.stdin.close()
        except BrokenPipeError:
            pass
        proc.wait(timeout=5)
        sys.stdout.buffer.write(b"OK\n")
        sys.stdout.buffer.flush()
        return 0

    if cmd == b"PASTE":
        try:
            res = subprocess.run(
                ["wl-paste", "--no-newline"],
                capture_output=True,
                timeout=5,
            )
            if res.returncode == 0 and res.stdout:
                sys.stdout.buffer.write(res.stdout)
                sys.stdout.buffer.flush()
        except Exception:
            pass
        return 0

    return 1


if __name__ == "__main__":
    raise SystemExit(main())
