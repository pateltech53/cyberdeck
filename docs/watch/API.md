# API reference

Base URL: `http://<pi-host>:8765/api/v1/`. JSON over HTTP on the local network.

**Authentication:** every endpoint except `/health` needs `Authorization: Bearer <CDC_TOKEN>`. A missing or wrong token returns `401 {"detail":"Missing or wrong token"}`. Tokens are compared in constant time and never logged. The service refuses to start without a token of at least 16 characters.

Interactive docs: `http://<pi-host>:8765/docs` (lists the endpoints; returns no data without the token).

Times are ISO 8601 in UTC. Every hardware value can be `null` when the Pi cannot read it; the watch then shows "Unavailable".

---

### GET /health (no token)
```json
{"ok": true, "service": "cyberdeck-companion", "version": "1.0.0", "time": "2026-12-10T17:13:42.68Z"}
```

### GET /status
```json
{
  "hostname": "cyberdeck",
  "cpu_percent": 12.5,
  "cpu_temp_c": 51.3,
  "memory":  {"used_bytes": 2147483648, "total_bytes": 8589934592, "percent": 25.0},
  "storage": {"used_bytes": 21474836480, "total_bytes": 127999999999, "percent": 16.8},
  "uptime_seconds": 273600,
  "boot_time": "2026-12-07T13:13:42Z",
  "network": {"connected": true, "interfaces": [{"name": "wlan0", "ipv4": "192.168.1.42", "is_up": true, "kind": "wifi"}]},
  "service_status": "ok",
  "ai_service": "idle",
  "measured_at": "2026-12-10T17:13:42.68Z"
}
```
- `cpu_percent`: all cores, since the previous request (psutil, non-blocking).
- `cpu_temp_c`: from `/sys/class/thermal/thermal_zone0/temp`; `null` if absent.
- `memory.used_bytes` is total minus *available*, which matches what `free -h` calls used.
- `storage` is for `CDC_DISK_PATH` (default `/`).
- Readings are cached for 1 s, so polling can't make the service busy.

### GET /ai/state
```json
{"state": "thinking", "message": "Thinking", "model": "llama3.2:1b", "generating": false, "preview": null,
 "changed_at": "2026-12-10T17:13:39Z"}
```
`state` is one of `idle`, `listening`, `processing`, `thinking`, `responding`, `error`, `offline`.
- `offline` until something reports a state (push mode).
- A busy state that nobody refreshes for 120 s falls back to `idle` with message "No recent update".
- `preview` is set only while `responding`, at most 140 characters.

### POST /ai/state (for your assistant)
Body (only `state` is required):
```json
{"state": "responding", "message": "optional, ≤200 chars", "preview": "partial answer…", "model": "llama3.2:1b"}
```
Returns the new state. An unknown state returns `422`. Long previews are cut to 140 characters with "…".

### GET /ai/response
```json
{"preview": "The capital of the UAE is Abu Dhabi.", "complete": true, "updated_at": "2026-12-10T17:14:02Z"}
```
Only the latest answer's preview, held in memory. No history is stored or served.

### GET /config
```json
{"version": "1.0.0", "hostname": "cyberdeck", "ai_provider": "push",
 "features": {"cpu_temperature": true, "bonjour": true, "ai_push": true, "ai_mock": false},
 "recommended_poll_seconds": 5}
```

## State mapping (Pi → watch)

Defined once, in `Shared/CompanionMood.swift`:

| Pi `state` | Watch shows | Berry |
|---|---|---|
| `idle` | IDLE | breathing, looking around, blinking |
| `listening` | LISTENING | wider eyes, violet waveforms, vents pulse |
| `processing`, `thinking` | THINKING | squinting, hand to chin, gear cloud, orbiting spark |
| `responding` | RESPONDING | happy eyes, one hop, talking equaliser, sparkles |
| `error` | ERROR | red ✕ eyes, wilted leaves, warning triangle, shakes |
| `offline`, or Pi unreachable | OFFLINE | asleep: dim eyes, drooping, drifting "z" |
| anything new | IDLE | (an unknown value never breaks decoding) |

## Bonjour

When `zeroconf` is installed, the service advertises `_cyberdeck._tcp` on port 8765. watchOS doesn't let ordinary apps browse Bonjour (see ARCHITECTURE.md), so the watch uses the hostname; the advertisement is there for other clients, such as a future iPhone app. Check it from a Mac with `dns-sd -B _cyberdeck._tcp`.

## Desktop chat app endpoints (v1.1)

Used by `cyberdeck-chat` (the ChatGPT-style desktop window). All need the bearer token. The Pi stores no conversation history: the app sends the whole conversation each time.

| Method | Path | What it does |
| --- | --- | --- |
| GET | `/api/v1/models` | `{provider, models[], default, error}`. `provider` is `ollama` or `mock`. With Ollama stopped, `error` says so (still 200). |
| POST | `/api/v1/chat` | Body `{messages: [{role, content}], model?}`. Answers `text/event-stream`: `data: {"type":"token","text":"…"}` many times, then `{"type":"done"}` or `{"type":"error","message":"…"}`. A system prompt (`CDC_SYSTEM_PROMPT`) is added if the first message isn't one. |
| POST | `/api/v1/transcribe` | Body: raw audio (`audio/webm`, `audio/ogg` or `audio/wav`, max 15 MB). Answers `{text}`. 501 if `faster-whisper` isn't installed, 400 if empty, 413 if too long. |

While a chat reply streams, the backend reports AI state to itself (thinking → responding with a preview → idle, or error), so Berry on the watch follows the desktop chat. This needs `CDC_AI_PROVIDER=push`.

Settings (in `.env`): `CDC_LLM_PROVIDER=mock|ollama`, `CDC_OLLAMA_URL`, `CDC_MODEL_NAME` (empty = first installed model), `CDC_SYSTEM_PROMPT`, `CDC_WHISPER_MODEL` (default `tiny.en`), `CDC_CORS_ORIGINS` (default `app://local`, `http://localhost:5174`, `http://127.0.0.1:5174`).
