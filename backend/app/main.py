"""Cyberdeck Companion API for Raspberry Pi 5.

Run:  python3 -m app   (or: uvicorn --factory app.main:create_app --host 0.0.0.0 --port 8765)
"""

from __future__ import annotations

import hmac
import json
import logging
import time
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from pathlib import Path

from fastapi import Depends, FastAPI, HTTPException, Request, status
from fastapi.concurrency import run_in_threadpool
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.config import Settings, load_settings
from app.models.schemas import (
    AIResponse,
    AIState,
    AIStateName,
    AIStateUpdate,
    ChatRequest,
    Config,
    Health,
    ModelList,
    PairClaim,
    PairCode,
    PairResult,
    SystemStatus,
    Transcript,
)
from app.services.ai_state import AIStateProvider, create_provider
from app.services.discovery import Advertiser
from app.services.knowledge import KnowledgeBase
from app.services.llm import LLMError, LLMProvider, create_llm
from app.services.pairing import Pairing
from app.services.transcribe import Transcriber, TranscriptionUnavailable
from app.services.system_monitor import SystemMonitor

log = logging.getLogger("cyberdeck")
MAX_AUDIO_BYTES = 15 * 1024 * 1024  # about two minutes of Opus audio
bearer = HTTPBearer(auto_error=False)


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or load_settings()
    if not settings.token or len(settings.token) < 16:
        raise RuntimeError(
            "CDC_TOKEN is missing or shorter than 16 characters. "
            "Create one with: python3 -c 'import secrets; print(secrets.token_urlsafe(24))' "
            "and put it in PiBackend/.env"
        )

    monitor = SystemMonitor(settings.disk_path, settings.status_cache_seconds)
    provider: AIStateProvider = create_provider(settings.ai_provider, settings.model_name)
    advertiser = Advertiser(settings.service_name, settings.port, settings.version)
    llm: LLMProvider = create_llm(settings.llm_provider, settings.ollama_url, settings.model_name)
    transcriber = Transcriber(settings.whisper_model, settings.whisper_dir)
    knowledge = KnowledgeBase(Path(settings.knowledge_dir) if settings.knowledge_enabled and settings.knowledge_dir else None)
    pairing = Pairing()
    if knowledge.errors:
        log.warning("knowledge files: %s", "; ".join(knowledge.errors[:5]))

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        if settings.enable_bonjour:
            advertiser.start()
        yield
        advertiser.stop()

    app = FastAPI(
        title="Cyberdeck Companion API",
        version=settings.version,
        lifespan=lifespan,
        # Docs pages are handy on the LAN; they reveal no data without the token.
        docs_url="/docs",
        redoc_url=None,
    )
    # Only the chat app's own origins may call the API from a web page.
    app.add_middleware(
        CORSMiddleware,
        allow_origins=list(settings.cors_origins),
        allow_methods=["GET", "POST"],
        allow_headers=["Authorization", "Content-Type"],
    )
    app.state.settings = settings
    app.state.provider = provider
    app.state.monitor = monitor

    def require_token(creds: HTTPAuthorizationCredentials | None = Depends(bearer)) -> None:
        # Constant-time compare; the token is never logged.
        if creds is None or not hmac.compare_digest(creds.credentials.encode(), settings.token.encode()):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Missing or wrong token",
                headers={"WWW-Authenticate": "Bearer"},
            )

    auth = [Depends(require_token)]

    @app.get("/api/v1/health", response_model=Health)
    def health() -> Health:
        # No token needed: it says only that the service is up.
        return Health(version=settings.version, time=datetime.now(timezone.utc))

    @app.get("/api/v1/status", response_model=SystemStatus, dependencies=auth)
    def system_status() -> SystemStatus:
        sample = monitor.sample()
        return SystemStatus(**sample, service_status="ok", ai_service=provider.current().state)

    @app.get("/api/v1/ai/state", response_model=AIState, dependencies=auth)
    def ai_state() -> AIState:
        return provider.current()

    @app.post("/api/v1/ai/state", response_model=AIState, dependencies=auth)
    def report_ai_state(update: AIStateUpdate) -> AIState:
        return provider.report(update)

    @app.get("/api/v1/ai/response", response_model=AIResponse, dependencies=auth)
    def ai_response() -> AIResponse:
        return provider.latest_response()

    # ---- Desktop chat app ----

    @app.get("/api/v1/models", response_model=ModelList, dependencies=auth)
    def models() -> ModelList:
        try:
            names = llm.models()
            return ModelList(provider=llm.name, models=names, default=settings.model_name or (names[0] if names else None))
        except LLMError as exc:
            return ModelList(provider=llm.name, models=[], error=str(exc))

    def report(state: AIStateName, preview: str | None = None, message: str | None = None) -> None:
        # Berry on the watch follows the chat. Never let a report break a reply.
        try:
            provider.report(AIStateUpdate(state=state, preview=preview, message=message, model=settings.model_name))
        except Exception:  # noqa: BLE001
            log.debug("state report failed", exc_info=True)

    @app.post("/api/v1/chat", dependencies=auth)
    def chat(req: ChatRequest) -> StreamingResponse:
        """Streams the reply as Server-Sent Events: token…, then done (or error).

        The conversation lives in the app; nothing is written to disk here.
        """
        messages = [m.model_dump() for m in req.messages]
        if settings.system_prompt and messages[0]["role"] != "system":
            messages.insert(0, {"role": "system", "content": settings.system_prompt})

        # Local knowledge: find passages for the latest question and give them to the model.
        hits = []
        last_user = next((i for i in range(len(messages) - 1, -1, -1) if messages[i]["role"] == "user"), None)
        if last_user is not None and knowledge.passages:
            question = messages[last_user]["content"]
            hits = knowledge.search(question)
            if hits:
                messages[last_user] = {"role": "user", "content": (
                    "Use these notes if they answer the question. If they don't, answer normally "
                    "and say if you are unsure.\n\nNotes:\n" + knowledge.context_block(hits)
                    + "\n\nQuestion: " + question)}

        def events():
            sse = lambda obj: f"data: {json.dumps(obj)}\n\n"  # noqa: E731
            if hits:
                yield sse({"type": "sources", "items": [p.public() for p, _ in hits]})
            report(AIStateName.thinking)
            reply, last_report, finished = "", 0, False
            try:
                for piece in llm.stream(messages, req.model):
                    reply += piece
                    if len(reply) - last_report >= 40:
                        report(AIStateName.responding, preview=reply)
                        last_report = len(reply)
                    yield sse({"type": "token", "text": piece})
                finished = True
                report(AIStateName.responding, preview=reply or " ")
                report(AIStateName.idle)
                yield sse({"type": "done"})
            except LLMError as exc:
                finished = True
                report(AIStateName.error, message=str(exc)[:200])
                yield sse({"type": "error", "message": str(exc)})
            finally:
                if not finished:  # the app stopped the reply
                    report(AIStateName.idle)

        return StreamingResponse(events(), media_type="text/event-stream",
                                 headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})

    @app.post("/api/v1/transcribe", response_model=Transcript, dependencies=auth)
    async def transcribe(request: Request) -> Transcript:
        """Body: the raw recording (audio/webm or audio/wav). Answers 501 without faster-whisper."""
        audio = await request.body()
        if not audio:
            raise HTTPException(status_code=400, detail="No audio received")
        if len(audio) > MAX_AUDIO_BYTES:
            raise HTTPException(status_code=413, detail="Recording too long")
        if not transcriber.available():
            raise HTTPException(status_code=501, detail="Voice input needs faster-whisper on the Pi: pip install faster-whisper")
        ctype = request.headers.get("content-type", "")
        suffix = ".wav" if "wav" in ctype else ".ogg" if "ogg" in ctype else ".webm"
        report(AIStateName.processing, message="Transcribing")
        try:
            text = await run_in_threadpool(transcriber.transcribe, audio, suffix)
        except TranscriptionUnavailable as exc:
            raise HTTPException(status_code=501, detail=str(exc)) from exc
        except Exception as exc:  # noqa: BLE001
            log.warning("transcription failed: %s", type(exc).__name__)
            raise HTTPException(status_code=422, detail="Could not understand that recording") from exc
        finally:
            report(AIStateName.idle)
        return Transcript(text=text)

    @app.get("/api/v1/knowledge/search", dependencies=auth)
    def knowledge_search(q: str = "", k: int = 3) -> dict:
        return {"count": len(knowledge.passages),
                "results": [{**p.public(), "score": round(s, 2), "text": p.text} for p, s in knowledge.search(q, k=min(max(k, 1), 10))]}

    # ---- Watch pairing: a 6-digit code instead of typing the token ----

    @app.post("/api/v1/pair/code", response_model=PairCode, dependencies=auth)
    def pair_code() -> PairCode:
        code, ttl = pairing.new_code()
        return PairCode(code=code, expires_in=int(ttl))

    @app.post("/api/v1/pair/claim", response_model=PairResult)
    def pair_claim(claim: PairClaim) -> PairResult:
        # No token needed: the code is the proof. Wrong guesses burn the code.
        if not pairing.claim(claim.code):
            time.sleep(0.5)  # slows guessing further
            raise HTTPException(status_code=403, detail="That code is wrong or has expired. Make a new one on the Pi.")
        log.info("a device paired with a pairing code")
        return PairResult(token=settings.token, service=settings.service_name)

    @app.get("/api/v1/config", response_model=Config, dependencies=auth)
    def config(request: Request) -> Config:
        return Config(
            version=settings.version,
            hostname=monitor.sample()["hostname"],
            ai_provider=settings.ai_provider,
            features={
                "cpu_temperature": monitor.sample()["cpu_temp_c"] is not None,
                "bonjour": settings.enable_bonjour,
                "ai_push": settings.ai_provider == "push",
                "ai_mock": settings.ai_provider == "mock",
                "chat": True,
                "chat_mock": llm.name == "mock",
                "voice": transcriber.available(),
                "voice_offline": transcriber.model_ready() and transcriber.available(),
                "knowledge": bool(knowledge.passages),
                "pairing": True,
            },
        )

    return app
