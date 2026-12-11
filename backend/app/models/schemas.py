"""Response models. These are the API contract the watch decodes.

Every hardware metric is optional: a value the Pi cannot read is sent as null,
never invented.
"""

from __future__ import annotations

from datetime import datetime
from enum import Enum
from typing import Literal

from pydantic import BaseModel, Field


class AIStateName(str, Enum):
    idle = "idle"
    listening = "listening"
    processing = "processing"
    thinking = "thinking"
    responding = "responding"
    error = "error"
    offline = "offline"


class Health(BaseModel):
    ok: bool = True
    service: str = "cyberdeck-companion"
    version: str
    time: datetime


class Usage(BaseModel):
    used_bytes: int | None = None
    total_bytes: int | None = None
    percent: float | None = Field(default=None, ge=0, le=100)


class NetworkInterface(BaseModel):
    name: str
    ipv4: str | None = None
    is_up: bool
    kind: str = Field(description="wifi, ethernet or other")


class Network(BaseModel):
    connected: bool
    interfaces: list[NetworkInterface] = []


class SystemStatus(BaseModel):
    hostname: str
    cpu_percent: float | None = Field(default=None, ge=0, le=100)
    cpu_temp_c: float | None = None
    memory: Usage
    storage: Usage
    uptime_seconds: int | None = None
    boot_time: datetime | None = None
    network: Network
    service_status: str = "ok"
    ai_service: AIStateName
    measured_at: datetime


class AIState(BaseModel):
    state: AIStateName
    message: str | None = Field(default=None, max_length=80)
    model: str | None = None
    generating: bool = False
    preview: str | None = Field(default=None, max_length=140)
    changed_at: datetime


class AIStateUpdate(BaseModel):
    """What your assistant POSTs to report its state."""

    state: AIStateName
    message: str | None = Field(default=None, max_length=200)
    model: str | None = None
    preview: str | None = Field(default=None, max_length=2000)


class AIResponse(BaseModel):
    preview: str | None = None
    complete: bool = False
    updated_at: datetime | None = None


class Config(BaseModel):
    version: str
    hostname: str
    ai_provider: str
    features: dict[str, bool]
    recommended_poll_seconds: int = 5


# ---- Desktop chat app ----

class ChatMessage(BaseModel):
    role: Literal["system", "user", "assistant"]
    content: str = Field(max_length=32_000)


class ChatRequest(BaseModel):
    """The whole conversation is sent each time; the Pi keeps no history."""

    messages: list[ChatMessage] = Field(min_length=1, max_length=200)
    model: str | None = Field(default=None, max_length=120)


class ModelList(BaseModel):
    provider: str
    models: list[str]
    default: str | None = None
    error: str | None = None


class Transcript(BaseModel):
    text: str


class PairCode(BaseModel):
    code: str
    expires_in: int


class PairClaim(BaseModel):
    code: str = Field(min_length=6, max_length=6, pattern=r"^\d{6}$")


class PairResult(BaseModel):
    token: str
    service: str
