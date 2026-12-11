"""Drop-in helper for YOUR assistant: tell the watch what it is doing.

Copy this file next to your assistant's code (standard library only), then:

    from cyberdeck_reporter import report_state
    report_state("listening")
    report_state("thinking")
    report_state("responding", preview=partial_text)
    report_state("idle", preview=final_text)
    report_state("error", message="Model failed to load")

It never raises: if the companion service is down, your assistant carries on.
Settings come from the same .env the service uses (CDC_TOKEN, CDC_PORT).
"""

from __future__ import annotations

import json
import os
import urllib.request
from pathlib import Path

_ENV = Path(__file__).resolve().parent / ".env"
_VALID = {"idle", "listening", "processing", "thinking", "responding", "error", "offline"}


def _setting(key: str, default: str = "") -> str:
    if key in os.environ:
        return os.environ[key]
    if _ENV.is_file():
        for line in _ENV.read_text().splitlines():
            if line.strip().startswith(f"{key}="):
                return line.split("=", 1)[1].strip().strip('"').strip("'")
    return default


def report_state(state: str, message: str | None = None, preview: str | None = None,
                 model: str | None = None, timeout: float = 0.5) -> bool:
    if state not in _VALID:
        raise ValueError(f"state must be one of {sorted(_VALID)}")
    body = {"state": state, "message": message, "preview": preview, "model": model}
    url = f"http://127.0.0.1:{_setting('CDC_PORT', '8765')}/api/v1/ai/state"
    req = urllib.request.Request(
        url,
        data=json.dumps({k: v for k, v in body.items() if v is not None}).encode(),
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {_setting('CDC_TOKEN')}"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status == 200
    except Exception:
        return False


if __name__ == "__main__":
    import sys
    print(report_state(sys.argv[1] if len(sys.argv) > 1 else "idle",
                       preview=sys.argv[2] if len(sys.argv) > 2 else None))
