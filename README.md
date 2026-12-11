# Cyberdeck

An offline AI assistant for the Raspberry Pi 5: a fine-tuned SmolLM2-360M model, a desktop chat app, offline voice, local knowledge search, and an Apple Watch companion.

```
apps/desktop/   Cyberdeck Chat (Electron + React): chat, Berry, SiriWave orb, Dictation Dune voice panel
apps/watch/     Apple Watch companion (SwiftUI, watchOS 26)
backend/        FastAPI service on the Pi: chat (Ollama), voice (faster-whisper), knowledge, watch API
model/          Scripts to merge the LoRA, make GGUF files, and the Ollama Modelfile (no weights in git)
knowledge/      Dataset used for offline knowledge search (+ sources and verification status)
scripts/        install.sh, the one-command installer
docs/           Watch app documentation
```

## Install on a Raspberry Pi 5

Needs 64-bit Raspberry Pi OS (Bookworm or Trixie), 2 GB+ RAM (4 GB+ recommended) and about 3 GB of free space. Open a terminal and run:

```bash
curl -fsSL https://raw.githubusercontent.com/pateltech53/cyberdeck/main/scripts/install.sh | bash
```

To read the script before running it:

```bash
curl -fsSLO https://raw.githubusercontent.com/pateltech53/cyberdeck/main/scripts/install.sh && less install.sh && bash install.sh
```

The installer:
- checks the Pi (64-bit OS, RAM and disk);
- installs packages, Ollama and the AI model (downloaded from GitHub Releases, with a checksum check);
- sets up the backend with a new private token in `backend/.env` (mode 600) and downloads the voice model;
- runs the backend as the `cyberdeck-backend` service;
- installs Cyberdeck Chat into the menu (Accessories), on the desktop and at autostart.

It is safe to run again: re-running updates everything and keeps your token. Its log is `~/.cache/cyberdeck/install.log`.

Options are environment variables: `CYBERDECK_AUTOSTART=0` turns off autostart, `CYBERDECK_DIR=…` changes the install folder, and `CYBERDECK_GGUF=/path/file.gguf` uses a model file you copied over yourself.

**First launch:** in Cyberdeck Chat's settings, set the backend URL to `http://127.0.0.1:8765` and paste the token from `grep CDC_TOKEN ~/cyberdeck/backend/.env`.

**Apple Watch:** in the watch's Settings, enter the Pi's IP or `<hostname>.local` as Host. Then tap **Pair with code** and type the 6-digit code from `cyberdeck-pair` (or from Cyberdeck Chat → Settings → Pair Apple Watch). Codes work once, for 2 minutes, and are discarded after 5 wrong tries. Typing the token by hand is still available under Advanced.

## Offline vs internet

| Works fully offline (after install) | Needs internet |
|---|---|
| Chat with the fine-tuned model (Ollama, local) | Running the installer (packages, Ollama, model and app downloads) |
| Chat history (stored in the app) | Updating (re-running the installer) |
| Voice to text (faster-whisper tiny.en, pre-downloaded) | Building the model on a Mac (base model from Hugging Face) |
| Knowledge search over `knowledge/` | |
| Apple Watch status and pairing (same Wi-Fi, local network only) | |

Knowledge answers show which entries were used. Entries are marked **not verified** unless the sources file says "Verified" or "Confirmed". Some UAE emergency numbers in the dataset still say NEEDS VERIFICATION (see `knowledge/DATASET_README.md`). Don't rely on them in an emergency without checking.

## The AI model

See [model/README.md](model/README.md) for exactly which files go where. In short:

1. Put the LoRA adapter files in `model/adapter/` (already there in the local repo, never committed).
2. Put the 8 files of `HuggingFaceTB/SmolLM2-360M-Instruct` in `model/base/`.
3. Run `model/scripts/build_gguf.sh`. This makes `model/dist/cyberdeck-smollm2-360m-q8_0.gguf` (recommended) and a Q4_K_M version, plus `SHA256SUMS`.
4. Upload the `.gguf` file and `SHA256SUMS` to a GitHub Release. The installer downloads them from there. Weights never go in git.

## Publishing a release

1. Push a tag (for example `git tag v1.0.0 && git push --tags`).
2. `.github/workflows/release.yml` builds `cyberdeck-chat-linux-arm64.tar.gz` on an arm64 runner and attaches it to the release.
3. Add the model files to the same release by hand.

## Deployment checklist

- [ ] `model/base/` filled, `build_gguf.sh` run, `evaluate.py` reviewed (`model/build/EVALUATION.md`)
- [ ] Release created with `cyberdeck-chat-linux-arm64.tar.gz`, `cyberdeck-smollm2-360m-q8_0.gguf` and `SHA256SUMS`
- [ ] On the Pi: installer finishes with no ERROR
- [ ] `curl http://127.0.0.1:8765/api/v1/health` returns `ok: true`
- [ ] `ollama list` shows `cyberdeck`
- [ ] Cyberdeck Chat opens from the menu; a reply streams; Settings shows no mock-mode warning
- [ ] Voice: hold the mic, speak, and text appears, with Wi-Fi turned off
- [ ] Ask "ambulance number UAE" and the sources are shown
- [ ] Window fits an 800×480 screen
- [ ] Watch: `cyberdeck-pair` code accepted; status shows on the watch
- [ ] Reboot: the backend and the app come back by themselves

## What has been tested where

| | macOS (dev Mac) | Linux | Real Pi 5 |
|---|---|---|---|
| Backend tests (34: chat, knowledge, pairing, auth, defaults) | ✅ passed | not run | **not tested** |
| Watch app build and 23 tests; pairing tried in the simulator against a local backend | ✅ (simulator only) | — | — (no real watch) |
| Desktop app typecheck | ✅ | not run | **not tested** |
| LoRA merge → GGUF → Q8_0/Q4_K_M → Ollama, on a stand-in model with random weights | ✅ | not run | **not tested** |
| Real fine-tuned model quality | waiting for base files | — | **not tested** |
| `install.sh` | syntax check only (`bash -n`) | **not run** | **not tested** |

Nothing has been run on real Raspberry Pi hardware yet. Treat the first install as a test, and send `~/.cache/cyberdeck/install.log` if anything fails.

## Security

- The token is created on the Pi, stored in `backend/.env` (mode 600), kept encrypted by the desktop app, and saved in the watch's Keychain. It is never committed or logged.
- The backend is for your local network only. Don't port-forward it to the internet.
- `.gitignore` excludes `.env`, model weights, build output and `knowledge/private/`.
