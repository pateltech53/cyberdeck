# Connecting your real assistant

The watch never talks to the LLM. Your assistant tells the companion service what it is doing, and the watch reads that.

```
your assistant ──POST /api/v1/ai/state──▶ companion service ◀──GET── Apple Watch
   (on the Pi)        (localhost only)          (on the Pi)            (Wi-Fi)
```

There is no assistant code in this workspace yet, so nothing here assumes Ollama, llama.cpp or anything else. The hook is the same for all of them.

## Step 1: copy the helper

Copy `PiBackend/cyberdeck_reporter.py` into your assistant's folder. It uses only the standard library, reads `CDC_TOKEN` and `CDC_PORT` from the environment or from `.env` beside it, waits at most 0.5 s per call, and **never raises**: if the companion service is down, your assistant carries on. Either copy `.env` next to it too, or export the variables:

```bash
export CDC_TOKEN=your-token CDC_PORT=8765
```

## Step 2: report at the five moments that matter

```python
from cyberdeck_reporter import report_state

report_state("listening")                       # microphone opens / waiting for typed input
text = listen()

report_state("thinking")                        # prompt sent to the model
partial = ""
try:
    for chunk in model.stream(text):            # however your LLM streams tokens
        partial += chunk
        if len(partial) % 40 < len(chunk):      # every ~40 characters, not every token
            report_state("responding", preview=partial)
    report_state("idle", preview=partial)       # done; the watch keeps this as "Latest answer"
except Exception as e:
    report_state("error", message=str(e)[:80])
```

Rules of thumb:
- Don't report on every token: every 40 or so characters is plenty (the watch polls every 2 s while busy).
- Use `processing` for work that isn't "thinking", such as loading the model or transcribing audio. The watch shows both as THINKING.
- If your assistant stops without reporting, the service falls back to `idle` after 120 s by itself.
- Never put anything private in `message` or `preview` that you wouldn't want shown on your wrist. Only the latest preview is kept, in memory, and capped at 140 characters.

## Try it without an assistant

With the service running on the Pi:
```bash
cd ~/CyberdeckCompanion/PiBackend
.venv/bin/python cyberdeck_reporter.py thinking
```
```bash
.venv/bin/python cyberdeck_reporter.py responding "Hello from the Pi"
```
```bash
.venv/bin/python cyberdeck_reporter.py idle "Hello from the Pi"
```
Each prints `True`, and Berry changes within about 2 seconds.

## Alternative: poll instead of push

If you'd rather not touch your assistant's code, write a provider class with the same three methods as `PushAIProvider` (`current`, `latest_response`, `report`) in `app/services/ai_state.py`, for example one that asks Ollama's `/api/ps` whether a model is loaded, and return it from `create_provider()`. Pushing is still better: only the assistant knows whether it is listening or thinking.

## Cloud models

If you ever use a cloud model, its API key belongs in the assistant's environment on the Pi. Never put it in the watch app or in this service's responses.
