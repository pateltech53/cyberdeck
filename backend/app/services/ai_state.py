"""The AI adapter: where the watch learns what your assistant is doing.

Two providers share one interface:

* PushAIProvider (default): your assistant reports its own state by calling
  POST /api/v1/ai/state, or `report_state()` from cyberdeck_reporter.py. If it
  has not reported for `stale_after` seconds while busy, the state falls back
  to idle; if it never reported, the state is offline.
* MockAIProvider: cycles through every state on a timer, for development.

To plug in a different source (for example polling Ollama), write a class with
the same three methods and choose it in create_provider().

Privacy: only a short preview of the latest response is kept, in memory. No
conversation history is stored or served.
"""

from __future__ import annotations

import threading
import time
from datetime import datetime, timezone
from typing import Protocol

from app.models.schemas import AIResponse, AIState, AIStateName, AIStateUpdate

PREVIEW_LIMIT = 140
MESSAGE_LIMIT = 80

DEFAULT_MESSAGES = {
    AIStateName.idle: "Ready",
    AIStateName.listening: "Listening",
    AIStateName.processing: "Processing",
    AIStateName.thinking: "Thinking",
    AIStateName.responding: "Responding",
    AIStateName.error: "Assistant error",
    AIStateName.offline: "Assistant not running",
}


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _clip(text: str | None, limit: int) -> str | None:
    if text is None:
        return None
    text = " ".join(text.split())
    return text if len(text) <= limit else text[: limit - 1].rstrip() + "…"


class AIStateProvider(Protocol):
    def current(self) -> AIState: ...
    def latest_response(self) -> AIResponse: ...
    def report(self, update: AIStateUpdate) -> AIState: ...


class PushAIProvider:
    BUSY = {AIStateName.listening, AIStateName.processing, AIStateName.thinking, AIStateName.responding}

    def __init__(self, model_name: str | None = None, stale_after: float = 120.0) -> None:
        self._lock = threading.Lock()
        self._model = model_name
        self._stale_after = stale_after
        self._state: AIState | None = None
        self._reported_at = 0.0
        self._response = AIResponse()

    def report(self, update: AIStateUpdate) -> AIState:
        with self._lock:
            now = _now()
            preview = _clip(update.preview, PREVIEW_LIMIT)
            if preview is not None:
                self._response = AIResponse(
                    preview=preview,
                    complete=update.state not in (AIStateName.responding,),
                    updated_at=now,
                )
            elif update.state == AIStateName.idle and self._response.preview:
                self._response = self._response.model_copy(update={"complete": True})
            changed = self._state is None or self._state.state != update.state
            self._state = AIState(
                state=update.state,
                message=_clip(update.message, MESSAGE_LIMIT) or DEFAULT_MESSAGES[update.state],
                model=update.model or self._model,
                generating=update.state == AIStateName.responding,
                preview=preview if update.state == AIStateName.responding else None,
                changed_at=now if changed else self._state.changed_at,
            )
            self._reported_at = time.monotonic()
            return self._state

    def current(self) -> AIState:
        with self._lock:
            if self._state is None:
                return AIState(
                    state=AIStateName.offline,
                    message=DEFAULT_MESSAGES[AIStateName.offline],
                    model=self._model,
                    changed_at=_now(),
                )
            if self._state.state in self.BUSY and time.monotonic() - self._reported_at > self._stale_after:
                # A busy state nobody has refreshed for minutes is not believable.
                return self._state.model_copy(
                    update={"state": AIStateName.idle, "message": "No recent update", "generating": False}
                )
            return self._state

    def latest_response(self) -> AIResponse:
        with self._lock:
            return self._response


class MockAIProvider:
    """Scripted cycle so the watch can be developed without an LLM."""

    SCRIPT: list[tuple[AIStateName, float, str | None]] = [
        (AIStateName.idle, 6, None),
        (AIStateName.listening, 4, None),
        (AIStateName.thinking, 5, None),
        (AIStateName.responding, 6, "The Pi 5 is running cool at the moment. CPU load is light and there is plenty of free memory."),
        (AIStateName.idle, 6, None),
        (AIStateName.processing, 3, None),
        (AIStateName.error, 4, None),
    ]

    def __init__(self, model_name: str | None = "mock-model") -> None:
        self._start = time.monotonic()
        self._model = model_name
        self._period = sum(s[1] for s in self.SCRIPT)

    def _at(self) -> tuple[AIStateName, str | None, float]:
        t = (time.monotonic() - self._start) % self._period
        elapsed = 0.0
        for state, length, preview in self.SCRIPT:
            if t < elapsed + length:
                return state, preview, time.monotonic() - (t - elapsed)
            elapsed += length
        return AIStateName.idle, None, time.monotonic()

    def current(self) -> AIState:
        state, preview, began = self._at()
        changed_at = datetime.fromtimestamp(time.time() - (time.monotonic() - began), tz=timezone.utc)
        return AIState(
            state=state,
            message=("Mock: " + DEFAULT_MESSAGES[state])[:MESSAGE_LIMIT],
            model=self._model,
            generating=state == AIStateName.responding,
            preview=_clip(preview, PREVIEW_LIMIT),
            changed_at=changed_at,
        )

    def latest_response(self) -> AIResponse:
        return AIResponse(preview=_clip(self.SCRIPT[3][2], PREVIEW_LIMIT), complete=True, updated_at=_now())

    def report(self, update: AIStateUpdate) -> AIState:  # accepted but ignored
        return self.current()


def create_provider(name: str, model_name: str | None) -> AIStateProvider:
    if name == "mock":
        return MockAIProvider(model_name or "mock-model")
    return PushAIProvider(model_name)
