import time

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.services.ai_state import MockAIProvider, PushAIProvider
from app.models.schemas import AIStateName, AIStateUpdate

TOKEN = "test-token-0123456789abcdef"
AUTH = {"Authorization": f"Bearer {TOKEN}"}


@pytest.fixture
def client():
    # Mock LLM for tests: no Ollama needed. Production defaults are tested separately.
    app = create_app(Settings(token=TOKEN, enable_bonjour=False, llm_provider="mock", knowledge_enabled=False))
    with TestClient(app) as c:
        yield c


def test_refuses_to_start_without_token():
    with pytest.raises(RuntimeError):
        create_app(Settings(token="", enable_bonjour=False))
    with pytest.raises(RuntimeError):
        create_app(Settings(token="short", enable_bonjour=False))


def test_health_is_public(client):
    r = client.get("/api/v1/health")
    assert r.status_code == 200
    assert r.json()["ok"] is True


@pytest.mark.parametrize("path", ["/api/v1/status", "/api/v1/ai/state", "/api/v1/ai/response", "/api/v1/config"])
def test_protected_endpoints_need_token(client, path):
    assert client.get(path).status_code == 401
    assert client.get(path, headers={"Authorization": "Bearer wrong-token-xxxxxxxx"}).status_code == 401
    assert client.get(path, headers=AUTH).status_code == 200


def test_status_shape(client):
    body = client.get("/api/v1/status", headers=AUTH).json()
    for key in ("hostname", "cpu_percent", "cpu_temp_c", "memory", "storage", "uptime_seconds",
                "network", "service_status", "ai_service", "measured_at"):
        assert key in body
    assert body["memory"]["total_bytes"] > 0
    assert 0 <= body["memory"]["percent"] <= 100
    # Temperature is a number or null, never invented.
    assert body["cpu_temp_c"] is None or isinstance(body["cpu_temp_c"], float)


def test_ai_state_offline_until_reported(client):
    assert client.get("/api/v1/ai/state", headers=AUTH).json()["state"] == "offline"


def test_ai_state_push_roundtrip(client):
    r = client.post("/api/v1/ai/state", headers=AUTH, json={"state": "thinking"})
    assert r.status_code == 200
    assert client.get("/api/v1/ai/state", headers=AUTH).json()["state"] == "thinking"
    client.post("/api/v1/ai/state", headers=AUTH, json={"state": "responding", "preview": "x" * 500})
    body = client.get("/api/v1/ai/state", headers=AUTH).json()
    assert body["generating"] is True
    assert len(body["preview"]) <= 140
    client.post("/api/v1/ai/state", headers=AUTH, json={"state": "idle"})
    resp = client.get("/api/v1/ai/response", headers=AUTH).json()
    assert resp["complete"] is True and resp["preview"].endswith("…")


def test_post_requires_token(client):
    assert client.post("/api/v1/ai/state", json={"state": "idle"}).status_code == 401


def test_invalid_state_rejected(client):
    assert client.post("/api/v1/ai/state", headers=AUTH, json={"state": "dancing"}).status_code == 422


def test_stale_busy_state_falls_back_to_idle():
    p = PushAIProvider(stale_after=0.01)
    p.report(AIStateUpdate(state=AIStateName.thinking))
    time.sleep(0.03)
    assert p.current().state == AIStateName.idle


def test_mock_provider_cycles():
    p = MockAIProvider()
    assert p.current().state in set(AIStateName)


def test_config_hides_secrets(client):
    body = client.get("/api/v1/config", headers=AUTH).text
    assert TOKEN not in body


# ---- Desktop chat app ----

import json as _json

from app.services.llm import LLMError, MockProvider


def _events(resp):
    return [_json.loads(line[6:]) for line in resp.text.splitlines() if line.startswith("data: ")]


@pytest.fixture
def chat_client(monkeypatch):
    monkeypatch.setattr(MockProvider, "__init__", lambda self, delay=0.0: setattr(self, "delay", 0.0))
    monkeypatch.setattr("app.services.llm.time.sleep", lambda _s: None)
    app = create_app(Settings(token=TOKEN, enable_bonjour=False, llm_provider="mock", knowledge_enabled=False))
    with TestClient(app) as c:
        yield c


@pytest.mark.parametrize("method,path", [("post", "/api/v1/chat"), ("get", "/api/v1/models"), ("post", "/api/v1/transcribe")])
def test_chat_endpoints_need_token(client, method, path):
    assert getattr(client, method)(path).status_code == 401


def test_chat_streams_tokens_then_done(chat_client):
    r = chat_client.post("/api/v1/chat", headers=AUTH, json={"messages": [{"role": "user", "content": "hello berry"}]})
    assert r.status_code == 200
    assert r.headers["content-type"].startswith("text/event-stream")
    events = _events(r)
    assert events[-1] == {"type": "done"}
    text = "".join(e["text"] for e in events if e["type"] == "token")
    assert "Mock mode" in text and "hello berry" in text
    # The watch saw the reply and is back to idle.
    assert chat_client.get("/api/v1/ai/state", headers=AUTH).json()["state"] == "idle"
    assert chat_client.get("/api/v1/ai/response", headers=AUTH).json()["preview"]


def test_chat_error_is_an_event_and_sets_error_state(chat_client, monkeypatch):
    def boom(self, messages, model):
        raise LLMError("Ollama is not running at http://127.0.0.1:11434")
        yield  # pragma: no cover
    monkeypatch.setattr(MockProvider, "stream", boom)
    events = _events(chat_client.post("/api/v1/chat", headers=AUTH, json={"messages": [{"role": "user", "content": "hi"}]}))
    assert events == [{"type": "error", "message": "Ollama is not running at http://127.0.0.1:11434"}]
    assert chat_client.get("/api/v1/ai/state", headers=AUTH).json()["state"] == "error"


def test_chat_validates_input(client):
    assert client.post("/api/v1/chat", headers=AUTH, json={"messages": []}).status_code == 422
    assert client.post("/api/v1/chat", headers=AUTH, json={"messages": [{"role": "robot", "content": "x"}]}).status_code == 422


def test_models_lists_mock(client):
    body = client.get("/api/v1/models", headers=AUTH).json()
    assert body["provider"] == "mock" and body["models"] == ["mock"]


def test_transcribe_rejects_empty_and_explains_missing_whisper(client, monkeypatch):
    assert client.post("/api/v1/transcribe", headers=AUTH, content=b"").status_code == 400
    monkeypatch.setattr("app.services.transcribe.Transcriber.available", lambda self: False)
    r = client.post("/api/v1/transcribe", headers={**AUTH, "Content-Type": "audio/webm"}, content=b"\x1aE\xdf\xa3")
    assert r.status_code == 501 and "faster-whisper" in r.json()["detail"]


def test_cors_allows_only_the_chat_app(client):
    ok = client.options("/api/v1/chat", headers={"Origin": "app://local", "Access-Control-Request-Method": "POST",
                                                 "Access-Control-Request-Headers": "authorization,content-type"})
    assert ok.headers.get("access-control-allow-origin") == "app://local"
    bad = client.options("/api/v1/chat", headers={"Origin": "https://evil.example", "Access-Control-Request-Method": "POST"})
    assert "access-control-allow-origin" not in bad.headers


# ---- Production defaults ----

def test_production_defaults_are_not_mock(monkeypatch):
    from app.config import load_settings
    for k in ("CDC_LLM_PROVIDER", "CDC_MODEL_NAME", "CDC_SYSTEM_PROMPT", "CDC_AI_PROVIDER"):
        monkeypatch.delenv(k, raising=False)
    s = load_settings(env_file=__import__("pathlib").Path("/nonexistent"))
    assert s.llm_provider == "ollama"
    assert s.model_name == "cyberdeck"
    assert s.ai_provider == "push"
    assert s.system_prompt == ""  # same prompt format as fine-tuning


def test_missing_ollama_is_a_clear_error_not_mock():
    app = create_app(Settings(token=TOKEN, enable_bonjour=False, ollama_url="http://127.0.0.1:9", knowledge_enabled=False))
    with TestClient(app) as c:
        m = c.get("/api/v1/models", headers=AUTH).json()
        assert m["provider"] == "ollama" and m["error"]
        ev = _events(c.post("/api/v1/chat", headers=AUTH, json={"messages": [{"role": "user", "content": "hi"}]}))
        assert ev[-1]["type"] == "error" and "Ollama" in ev[-1]["message"]


# ---- Local knowledge ----

from pathlib import Path as _Path

from app.services.knowledge import KnowledgeBase

KNOWLEDGE = _Path(__file__).resolve().parents[2] / "knowledge"


def test_knowledge_loads_dataset_and_finds_emergency_number():
    kb = KnowledgeBase(KNOWLEDGE)
    assert len(kb.passages) >= 50 and not kb.errors
    hits = kb.search("what number do I call for an ambulance")
    assert hits and any("998" in p.text for p, _ in hits)


def test_knowledge_ignores_unrelated_questions():
    kb = KnowledgeBase(KNOWLEDGE)
    assert kb.search("zzqx blorp fnord") == []


def test_knowledge_marks_unverified_entries():
    kb = KnowledgeBase(KNOWLEDGE)
    assert all(not p.verified for p in kb.passages if "NEEDS VERIFICATION" in p.text.upper())
    assert any(not p.verified for p in kb.passages)


def test_chat_sends_sources_and_grounds_the_prompt(monkeypatch):
    seen = {}

    def capture(self, messages, model):
        seen["messages"] = messages
        yield "ok"
    monkeypatch.setattr(MockProvider, "stream", capture)
    app = create_app(Settings(token=TOKEN, enable_bonjour=False, llm_provider="mock", knowledge_dir=str(KNOWLEDGE)))
    with TestClient(app) as c:
        ev = _events(c.post("/api/v1/chat", headers=AUTH, json={"messages": [{"role": "user", "content": "ambulance number UAE"}]}))
    assert ev[0]["type"] == "sources" and ev[0]["items"]
    assert "Notes:" in seen["messages"][-1]["content"] and "998" in seen["messages"][-1]["content"]
    assert seen["messages"][0]["role"] == "user"  # no system prompt added by default


# ---- Watch pairing ----

from app.services.pairing import Pairing


def test_pairing_code_gives_token_once(client):
    code = client.post("/api/v1/pair/code", headers=AUTH).json()["code"]
    assert len(code) == 6 and code.isdigit()
    r = client.post("/api/v1/pair/claim", json={"code": code})
    assert r.status_code == 200 and r.json()["token"] == TOKEN
    assert client.post("/api/v1/pair/claim", json={"code": code}).status_code == 403  # single use


def test_pairing_code_needs_token_to_create(client):
    assert client.post("/api/v1/pair/code").status_code == 401


def test_pairing_rejects_bad_format(client):
    assert client.post("/api/v1/pair/claim", json={"code": "12ab56"}).status_code == 422


def test_pairing_burns_code_after_five_wrong_guesses():
    p = Pairing()
    code, _ = p.new_code()
    wrong = f"{(int(code) + 1) % 1_000_000:06d}"
    for _ in range(5):
        assert not p.claim(wrong)
    assert not p.claim(code)


def test_pairing_code_expires():
    p = Pairing(ttl=0.01)
    code, _ = p.new_code()
    time.sleep(0.03)
    assert not p.claim(code)
