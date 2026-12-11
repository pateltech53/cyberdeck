"""The language model behind the chat window.

* OllamaProvider (CDC_LLM_PROVIDER=ollama): streams from a local Ollama server
  (default http://127.0.0.1:11434). Ollama is the usual way to run an LLM on a Pi 5.
* MockProvider (CDC_LLM_PROVIDER=mock, the default until you choose): streams a
  canned reply word by word, clearly labelled, so the app can be built and
  tested without a model.

To use something else (llama.cpp server, LM Studio, a Python model), write a
class with the same two methods and return it from create_llm().

Standard library only: no extra packages on the Pi.
"""

from __future__ import annotations

import json
import time
import urllib.error
import urllib.request
from typing import Iterator, Protocol


class LLMError(Exception):
    """A failure worth showing to the person, in plain words."""


class LLMProvider(Protocol):
    name: str

    def models(self) -> list[str]: ...
    def stream(self, messages: list[dict], model: str | None) -> Iterator[str]: ...


class OllamaProvider:
    name = "ollama"

    def __init__(self, base_url: str, default_model: str | None) -> None:
        self.base_url = base_url.rstrip("/")
        self.default_model = default_model

    def models(self) -> list[str]:
        try:
            with urllib.request.urlopen(f"{self.base_url}/api/tags", timeout=3) as r:
                return [m["name"] for m in json.load(r).get("models", [])]
        except (urllib.error.URLError, OSError, ValueError) as exc:
            raise LLMError(f"Ollama is not running at {self.base_url}") from exc

    def stream(self, messages: list[dict], model: str | None) -> Iterator[str]:
        model = model or self.default_model
        if not model:
            available = self.models()
            if not available:
                raise LLMError("No model is installed in Ollama. Run the installer again, or see model/README.md.")
            model = available[0]
        # keep_alive: stay loaded for 30 minutes so the next question starts fast.
        body = json.dumps({"model": model, "messages": messages, "stream": True, "keep_alive": "30m"}).encode()
        req = urllib.request.Request(f"{self.base_url}/api/chat", data=body,
                                     headers={"Content-Type": "application/json"}, method="POST")
        try:
            # Long timeout: a Pi can take a while to load a model the first time.
            resp = urllib.request.urlopen(req, timeout=300)
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode(errors="replace")[:200]
            if exc.code == 404 or "not found" in detail.lower():
                raise LLMError(f"The model '{model}' isn't installed in Ollama yet. "
                               "Run the installer again, or see model/README.md.") from exc
            raise LLMError(f"Ollama refused the request: {detail}") from exc
        except (urllib.error.URLError, OSError) as exc:
            raise LLMError(f"Ollama is not running at {self.base_url}") from exc
        with resp:
            for line in resp:
                if not line.strip():
                    continue
                try:
                    chunk = json.loads(line)
                except ValueError:
                    continue
                if chunk.get("error"):
                    raise LLMError(str(chunk["error"])[:200])
                piece = chunk.get("message", {}).get("content", "")
                if piece:
                    yield piece
                if chunk.get("done"):
                    return


class MockProvider:
    """Not a model. Says so, and streams at a believable pace."""

    name = "mock"

    def __init__(self, delay: float = 0.04) -> None:
        self.delay = delay

    def models(self) -> list[str]:
        return ["mock"]

    def stream(self, messages: list[dict], model: str | None) -> Iterator[str]:
        last = next((m["content"] for m in reversed(messages) if m.get("role") == "user"), "")
        reply = (
            "**Mock mode.** No language model is connected yet, so this is a placeholder reply.\n\n"
            f"You said: _{last[:160]}_\n\n"
            "To get real answers, install Ollama on the Pi, pull a model, and set "
            "`CDC_LLM_PROVIDER=ollama` in `PiBackend/.env`:\n\n"
            "```bash\ncurl -fsSL https://ollama.com/install.sh | sh\nollama pull llama3.2:1b\n```"
        )
        time.sleep(0.6)  # a moment of "thinking", like a real model loading the prompt
        for i, word in enumerate(reply.split(" ")):
            yield word if i == 0 else " " + word
            time.sleep(self.delay)


def create_llm(name: str, ollama_url: str, model: str | None) -> LLMProvider:
    if name == "ollama":
        return OllamaProvider(ollama_url, model)
    return MockProvider()
