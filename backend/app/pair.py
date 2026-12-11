"""Show a pairing code for the Apple Watch.

Run on the Pi:  cd backend && .venv/bin/python -m app.pair
(the installer also adds the command `cyberdeck-pair`)

Asks the running backend for a 6-digit code, valid for 2 minutes. On the
watch, open Settings → Pair with code and type it in.
"""

from __future__ import annotations

import json
import sys
import urllib.error
import urllib.request

from app.config import load_settings


def main() -> int:
    s = load_settings()
    if not s.token:
        print("CDC_TOKEN is not set in backend/.env. Run the installer first.", file=sys.stderr)
        return 1
    req = urllib.request.Request(f"http://127.0.0.1:{s.port}/api/v1/pair/code", method="POST",
                                 headers={"Authorization": f"Bearer {s.token}"})
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            body = json.load(r)
    except (urllib.error.URLError, OSError):
        print("The Cyberdeck backend isn't running. Start it with: sudo systemctl start cyberdeck-backend", file=sys.stderr)
        return 1
    code = body["code"]
    print()
    print("  Pairing code for your Apple Watch:")
    print()
    print(f"        {code[:3]} {code[3:]}")
    print()
    print(f"  Valid for {body['expires_in'] // 60} minutes, one use.")
    print("  On the watch: Settings → Pair with code.")
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
