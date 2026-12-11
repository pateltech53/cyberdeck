"""Service configuration, read from environment variables (or a .env file).

Nothing secret has a default. If CDC_TOKEN is empty the service refuses to start,
so it can never run unauthenticated by accident.
"""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path


def _load_dotenv(path: Path) -> None:
    """Minimal .env loader: KEY=VALUE lines, # comments. Real env vars win."""
    if not path.is_file():
        return
    for raw in path.read_text().splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


@dataclass(frozen=True)
class Settings:
    token: str
    host: str = "0.0.0.0"
    port: int = 8765
    # "mock" cycles through states for development; "push" waits for your
    # assistant to POST its state (see Documentation/AI_INTEGRATION.md).
    ai_provider: str = "push"
    disk_path: str = "/"
    # The Ollama model the chat uses: your fine-tune, built from model/Modelfile.
    model_name: str | None = "cyberdeck"
    enable_bonjour: bool = True
    service_name: str = "Cyberdeck"
    status_cache_seconds: float = 1.0
    version: str = "1.2.0"
    # The chat window: "ollama" (production) streams from the local Ollama server.
    # "mock" sends labelled placeholder replies and is for development only.
    llm_provider: str = "ollama"
    ollama_url: str = "http://127.0.0.1:11434"
    # Empty = no system message, so the model sees the same prompt format it was
    # fine-tuned with (its chat template adds SmolLM's default line). Set
    # CDC_SYSTEM_PROMPT to give it a persona instead; model/scripts/evaluate.py
    # measures which works better for your fine-tune.
    system_prompt: str = ""
    whisper_model: str = "tiny.en"
    # Folder holding the downloaded Whisper model, so voice works with no internet.
    whisper_dir: str | None = None
    # Local knowledge search over the dataset files (offline).
    knowledge_enabled: bool = True
    knowledge_dir: str | None = None
    # Origins allowed to call the API from a browser page (the desktop chat app).
    cors_origins: tuple[str, ...] = ("app://local", "http://localhost:5174", "http://127.0.0.1:5174")
    extra: dict = field(default_factory=dict)


def load_settings(env_file: Path | None = None) -> Settings:
    _load_dotenv(env_file or Path(__file__).resolve().parent.parent / ".env")
    return Settings(
        token=os.environ.get("CDC_TOKEN", "").strip(),
        host=os.environ.get("CDC_HOST", "0.0.0.0"),
        port=int(os.environ.get("CDC_PORT", "8765")),
        ai_provider=os.environ.get("CDC_AI_PROVIDER", "push").lower(),
        disk_path=os.environ.get("CDC_DISK_PATH", "/"),
        model_name=os.environ.get("CDC_MODEL_NAME", "cyberdeck") or None,
        enable_bonjour=os.environ.get("CDC_BONJOUR", "1") not in ("0", "false", "no"),
        service_name=os.environ.get("CDC_SERVICE_NAME", "Cyberdeck"),
        llm_provider=os.environ.get("CDC_LLM_PROVIDER", "ollama").lower(),
        ollama_url=os.environ.get("CDC_OLLAMA_URL", "http://127.0.0.1:11434"),
        system_prompt=os.environ.get("CDC_SYSTEM_PROMPT", ""),
        whisper_model=os.environ.get("CDC_WHISPER_MODEL", "tiny.en"),
        whisper_dir=os.environ.get("CDC_WHISPER_DIR") or None,
        knowledge_enabled=os.environ.get("CDC_KNOWLEDGE", "1") not in ("0", "false", "no"),
        knowledge_dir=os.environ.get("CDC_KNOWLEDGE_DIR") or str(Path(__file__).resolve().parent.parent.parent / "knowledge"),
        cors_origins=tuple(o.strip() for o in os.environ.get(
            "CDC_CORS_ORIGINS", ",".join(Settings.cors_origins)).split(",") if o.strip()),
    )
