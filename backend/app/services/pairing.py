"""Pairing codes, so the Apple Watch never needs the long token typed in.

1. Something that already has the token (the desktop app, or `python -m app.pair`
   on the Pi) asks for a code: a random 6-digit number, valid for 2 minutes.
2. The watch sends that code to POST /api/v1/pair/claim (no token needed) and
   gets the token back, which it keeps in its Keychain.

Safety: one code at a time, single use, expires after 2 minutes, and is thrown
away after 5 wrong guesses. Codes come from `secrets`, are compared in constant
time, and are never logged. Only works on your local network like the rest of
the API.
"""

from __future__ import annotations

import hmac
import secrets
import threading
import time

CODE_TTL = 120.0
MAX_FAILURES = 5


class Pairing:
    def __init__(self, ttl: float = CODE_TTL, max_failures: int = MAX_FAILURES) -> None:
        self.ttl, self.max_failures = ttl, max_failures
        self._lock = threading.Lock()
        self._code: str | None = None
        self._expires = 0.0
        self._failures = 0

    def new_code(self) -> tuple[str, float]:
        with self._lock:
            self._code = f"{secrets.randbelow(1_000_000):06d}"
            self._expires = time.monotonic() + self.ttl
            self._failures = 0
            return self._code, self.ttl

    def claim(self, code: str) -> bool:
        """True once for the right code within its lifetime. Wrong guesses count against it."""
        with self._lock:
            if self._code is None or time.monotonic() > self._expires:
                self._code = None
                return False
            if hmac.compare_digest(code.strip().encode(), self._code.encode()):
                self._code = None  # single use
                return True
            self._failures += 1
            if self._failures >= self.max_failures:
                self._code = None
            return False

    def active(self) -> bool:
        with self._lock:
            return self._code is not None and time.monotonic() <= self._expires
