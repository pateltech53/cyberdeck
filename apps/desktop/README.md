# Cyberdeck Chat

A ChatGPT-style desktop window for the AI on your Raspberry Pi 5, so you don't have to talk to it in a terminal.

- **Text box and replies:** answers stream in word by word, with Markdown, code blocks, Copy, Regenerate and Stop.
- **Sidebar:** your conversations, grouped by day and saved on this computer only.
- **Voice:** the mic button opens **Dictation Dune**. Its mound of glyphs moves with your voice. When you stop, the Pi transcribes the recording offline and the words fly into the box.
- **Loading:** while Berry thinks, a **Siri Wave** fluid-dots orb takes his place, next to a shimmering "Thinking…".
- **Watch link:** Berry on your Apple Watch shows the same state (thinking, responding, error) while the desktop chat works.

It talks to the same backend as the watch app: `CyberdeckCompanion/PiBackend`.

## About ".exe"

Raspberry Pi OS is Linux, so it can't run Windows `.exe` files. This builds the Linux equivalent: a standalone **arm64 program** with a menu entry and an icon. You double-click it like any other app; no terminal is needed after installing.

## 1. Set up the backend on the Pi (once)

In `CyberdeckCompanion/PiBackend/.env`:

```bash
CDC_AI_PROVIDER=push          # lets the watch follow the chat
CDC_LLM_PROVIDER=ollama       # real answers (use "mock" to test without a model)
CDC_MODEL_NAME=               # empty = first model Ollama has
```

Install a model with Ollama (a 1–3B model is a good size for a Pi 5):

```bash
curl -fsSL https://ollama.com/install.sh | sh
```

```bash
ollama pull llama3.2:1b
```

Optional, for voice input (about 150 MB, runs offline):

```bash
~/CyberdeckCompanion/PiBackend/.venv/bin/pip install faster-whisper
```

Then restart the backend: `sudo systemctl restart cyberdeck-companion`.

## 2. Install the app on the Pi

Copy `release/cyberdeck-chat-linux-arm64.tar.gz` to the Pi (USB stick, `scp`, …), then:

```bash
tar -xzf cyberdeck-chat-linux-arm64.tar.gz
```

```bash
cd cyberdeck-chat-linux-arm64 && ./install.sh
```

The installer asks for your password once, to set up Chromium's sandbox helper. Open **Cyberdeck Chat** from the menu. On first start, paste the token from:

```bash
grep CDC_TOKEN ~/CyberdeckCompanion/PiBackend/.env
```

If the app runs on the Pi itself, keep the address `http://127.0.0.1:8765`. You can also run it on another computer and point it at `http://raspberrypi.local:8765`.

On a small 7" screen: `cyberdeck-chat --fullscreen`. Ctrl+B hides the sidebar.

## Shortcuts

| Key | Does |
| --- | --- |
| Enter / Shift+Enter | Send / new line |
| Esc | Stop the reply, or close voice input |
| Ctrl+N | New chat |
| Ctrl+B | Show or hide the sidebar |

## Develop

```bash
npm install
```

```bash
npm run dev            # browser preview at http://localhost:5174
```

```bash
npm run electron       # build and open the desktop app
```

```bash
npm run package:pi     # -> release/cyberdeck-chat-linux-arm64.tar.gz
```

The two pasted components are in `src/components/ui/` (shadcn layout, unmodified): `dictation-dune.tsx` and `siri-wave.tsx`.

## Privacy and security

- The token lives in the Electron main process, encrypted with the system keyring when one is available (otherwise in a file only your user can read, mode 600). The web page never sees it and can only ask for a fixed list of backend paths.
- Conversations are stored in this app's local storage only. The backend keeps no history; the watch only ever sees a 140-character preview.
- Only microphone permission is ever granted. Audio is recorded only while the voice panel is listening, and goes only to your Pi.
- Dictation Dune's built-in `microphone` mode is **not** used: it relies on the browser's Web Speech API, which sends audio to Google and doesn't work in Electron.

## What has been tested

Tested on a Mac only: the browser preview against the real backend (mock and Ollama-down error), plus the Electron app (IPC bridge, encrypted token, streaming). The voice flow was checked with a simulated microphone and transcript, because the preview browser blocks the mic. The arm64 package was built and checked to be an aarch64 binary, but **it has not been run on a Raspberry Pi yet**, and neither has real transcription with faster-whisper.
