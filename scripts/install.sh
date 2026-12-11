#!/usr/bin/env bash
# Cyberdeck installer for Raspberry Pi 5 (64-bit Raspberry Pi OS).
#
#   curl -fsSL https://raw.githubusercontent.com/pateltech53/cyberdeck/main/scripts/install.sh | bash
#
# Safe to run again: it updates what's there and keeps your token and settings.
# Log: ~/.cache/cyberdeck/install.log
set -Eeuo pipefail

REPO="${CYBERDECK_REPO:-pateltech53/cyberdeck}"
BRANCH="${CYBERDECK_BRANCH:-main}"
APP_DIR="${CYBERDECK_DIR:-$HOME/cyberdeck}"
MODEL_TAG="${CYBERDECK_MODEL_TAG:-latest}"          # GitHub Release that holds the .gguf
MODEL_FILE="cyberdeck-smollm2-360m-q8_0.gguf"
LOG_DIR="$HOME/.cache/cyberdeck"; mkdir -p "$LOG_DIR"; LOG="$LOG_DIR/install.log"
exec > >(tee -a "$LOG") 2>&1

say()  { printf '\n\033[1;35m==>\033[0m %s\n' "$*"; }
ok()   { printf '    \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '    \033[33m!\033[0m %s\n' "$*"; }
die()  { printf '\n\033[31mERROR:\033[0m %s\n       Full log: %s\n' "$*" "$LOG"; exit 1; }
trap 'die "Step failed at line $LINENO. Fix the problem above and run the installer again (it is safe to re-run)."' ERR

release_url() { # $1 = asset name
  if [ "$MODEL_TAG" = latest ]; then echo "https://github.com/$REPO/releases/latest/download/$1"
  else echo "https://github.com/$REPO/releases/download/$MODEL_TAG/$1"; fi
}

echo "Cyberdeck installer — $(date)"

# ---------- 1. checks ----------
say "Checking this computer"
[ "$(id -u)" -ne 0 ] || die "Run this as your normal user, not with sudo. It asks for sudo itself when needed."
ARCH="$(uname -m)"
[ "$ARCH" = aarch64 ] || die "This needs 64-bit Raspberry Pi OS (aarch64). Found: $ARCH."
. /etc/os-release
case "${VERSION_CODENAME:-}" in bookworm|trixie) ok "OS: $PRETTY_NAME";; *) warn "Untested OS: ${PRETTY_NAME:-unknown}. Continuing.";; esac
grep -q "Raspberry Pi 5" /proc/device-tree/model 2>/dev/null && ok "Raspberry Pi 5" || warn "Not a Raspberry Pi 5 ($(tr -d '\0' </proc/device-tree/model 2>/dev/null || echo unknown)). Continuing."
MEM_MB=$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)
[ "$MEM_MB" -ge 1800 ] || die "Needs at least 2 GB RAM (found ${MEM_MB} MB)."
ok "RAM: ${MEM_MB} MB"
FREE_MB=$(df -Pm "$HOME" | awk 'NR==2{print $4}')
[ "$FREE_MB" -ge 3000 ] || die "Needs about 3 GB free disk space (found ${FREE_MB} MB)."
ok "Free disk: ${FREE_MB} MB"
sudo -v || die "This needs sudo to install packages."

# ---------- 2. packages ----------
say "Installing system packages"
sudo apt-get update -y
sudo apt-get install -y git curl ca-certificates python3 python3-venv python3-pip \
  libnss3 libatk-bridge2.0-0 libgtk-3-0 libgbm1 libasound2t64 2>/dev/null \
  || sudo apt-get install -y git curl ca-certificates python3 python3-venv python3-pip libnss3 libatk-bridge2.0-0 libgtk-3-0 libgbm1 libasound2
ok "Packages installed"

# ---------- 3. code ----------
say "Getting the Cyberdeck code into $APP_DIR"
if [ -d "$APP_DIR/.git" ]; then
  git -C "$APP_DIR" pull --ff-only || warn "Couldn't update (local changes?). Using what's there."
else
  git clone --depth 1 -b "$BRANCH" "https://github.com/$REPO.git" "$APP_DIR"
fi
ok "Code ready"

# ---------- 4. backend ----------
say "Setting up the backend (Python)"
cd "$APP_DIR/backend"
[ -d .venv ] || python3 -m venv .venv
.venv/bin/pip install --upgrade pip -q
.venv/bin/pip install -r requirements.txt -q
if [ ! -f .env ]; then
  cp .env.example .env
  TOKEN=$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')
  sed -i "s|^CDC_TOKEN=.*|CDC_TOKEN=$TOKEN|" .env
  ok "Created backend/.env with a new private token"
else
  ok "Kept your existing backend/.env"
fi
WHISPER_DIR="$APP_DIR/backend/models/whisper"
sed -i "s|^CDC_WHISPER_DIR=.*|CDC_WHISPER_DIR=$WHISPER_DIR|" .env
chmod 600 .env
if find "$WHISPER_DIR" -name model.bin 2>/dev/null | grep -q .; then ok "Voice model already downloaded"
else
  say "Downloading the voice model (Whisper tiny.en, ~75 MB) so voice works offline"
  .venv/bin/python -c "from faster_whisper import WhisperModel; WhisperModel('tiny.en', device='cpu', compute_type='int8', download_root='$WHISPER_DIR')" \
    && ok "Voice model ready" || warn "Voice model download failed. Chat still works; re-run the installer later for voice."
fi

# ---------- 5. Ollama + model ----------
say "Installing Ollama (runs the AI model locally)"
if command -v ollama >/dev/null; then ok "Ollama already installed ($(ollama --version 2>/dev/null | tail -1))"
else
  curl -fsSL https://ollama.com/install.sh | sh || die "Ollama install failed. Is ollama.com reachable from this network?"
fi
sudo systemctl enable --now ollama >/dev/null 2>&1 || true
for _ in $(seq 1 30); do curl -fs http://127.0.0.1:11434/api/tags >/dev/null && break; sleep 1; done
curl -fs http://127.0.0.1:11434/api/tags >/dev/null || die "Ollama didn't start. Check: sudo systemctl status ollama"

say "Installing the Cyberdeck AI model"
MODEL_DIR="$APP_DIR/model/dist"; mkdir -p "$MODEL_DIR"; cd "$MODEL_DIR"
if [ -n "${CYBERDECK_GGUF:-}" ]; then cp "$CYBERDECK_GGUF" "$MODEL_FILE"; ok "Using local file $CYBERDECK_GGUF"; fi
if [ ! -f "$MODEL_FILE" ]; then
  curl -fL --retry 3 -o "$MODEL_FILE.part" "$(release_url "$MODEL_FILE")" && mv "$MODEL_FILE.part" "$MODEL_FILE" \
    || { rm -f "$MODEL_FILE.part"; warn "Couldn't download the model from GitHub Releases."; }
fi
if [ -f "$MODEL_FILE" ]; then
  if curl -fsL -o SHA256SUMS "$(release_url SHA256SUMS)" 2>/dev/null; then
    grep " $MODEL_FILE\$" SHA256SUMS | sha256sum -c - || die "Model checksum mismatch. Delete $MODEL_DIR/$MODEL_FILE and re-run."
    ok "Checksum OK"
  else warn "No SHA256SUMS in the release; skipped checksum."; fi
  cp "$APP_DIR/model/Modelfile" ./Modelfile
  ollama create cyberdeck -f Modelfile
  ok "Model 'cyberdeck' installed in Ollama"
else
  warn "No model yet. Chat will say the model isn't installed. See model/README.md, then re-run this installer."
fi

# ---------- 6. backend service ----------
say "Starting the backend as a service"
sed -e "s|@USER@|$USER|g" -e "s|@APP_DIR@|$APP_DIR|g" "$APP_DIR/backend/deploy/cyberdeck-backend.service.in" \
  | sudo tee /etc/systemd/system/cyberdeck-backend.service >/dev/null
sudo systemctl daemon-reload
sudo systemctl enable cyberdeck-backend >/dev/null
sudo systemctl restart cyberdeck-backend
for _ in $(seq 1 20); do curl -fs http://127.0.0.1:8765/api/v1/health >/dev/null && break; sleep 1; done
curl -fs http://127.0.0.1:8765/api/v1/health >/dev/null && ok "Backend running on port 8765" \
  || warn "Backend not answering yet. Check: journalctl -u cyberdeck-backend -n 50"
sudo tee /usr/local/bin/cyberdeck-pair >/dev/null <<EOF
#!/bin/sh
cd "$APP_DIR/backend" && exec .venv/bin/python -m app.pair
EOF
sudo chmod 755 /usr/local/bin/cyberdeck-pair
ok "Added the command: cyberdeck-pair  (Apple Watch pairing code)"

# ---------- 7. desktop app ----------
say "Installing the Cyberdeck Chat desktop app"
DESK_DIR="$HOME/.local/share/cyberdeck-chat"
TMP=$(mktemp -d)
if curl -fL --retry 3 -o "$TMP/app.tar.gz" "$(release_url cyberdeck-chat-linux-arm64.tar.gz)"; then
  rm -rf "$DESK_DIR"; mkdir -p "$DESK_DIR"
  tar -xzf "$TMP/app.tar.gz" -C "$DESK_DIR" --strip-components=1
  sudo chown root:root "$DESK_DIR/chrome-sandbox" && sudo chmod 4755 "$DESK_DIR/chrome-sandbox"
  mkdir -p "$HOME/.local/share/applications" "$HOME/.config/autostart" "$HOME/.local/bin"
  ln -sf "$DESK_DIR/cyberdeck-chat" "$HOME/.local/bin/cyberdeck-chat"
  cat > "$HOME/.local/share/applications/cyberdeck-chat.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Cyberdeck Chat
Comment=Chat with your offline Cyberdeck AI
Exec=$DESK_DIR/cyberdeck-chat %U
Icon=$DESK_DIR/cyberdeck-chat.png
Terminal=false
Categories=Utility;Chat;
StartupWMClass=cyberdeck-chat
EOF
  if [ "${CYBERDECK_AUTOSTART:-1}" = 1 ]; then
    cp "$HOME/.local/share/applications/cyberdeck-chat.desktop" "$HOME/.config/autostart/"
    ok "Opens automatically at login (CYBERDECK_AUTOSTART=0 to turn off)"
  fi
  [ -d "$HOME/Desktop" ] && cp "$HOME/.local/share/applications/cyberdeck-chat.desktop" "$HOME/Desktop/" && chmod +x "$HOME/Desktop/cyberdeck-chat.desktop"
  ok "In the menu: Accessories → Cyberdeck Chat"
else
  warn "Couldn't download the desktop app from GitHub Releases. The backend still works."
fi
rm -rf "$TMP"

# ---------- done ----------
IP=$(hostname -I 2>/dev/null | awk '{print $1}')
say "Done"
cat <<EOF
    Desktop app:   Menu → Accessories → Cyberdeck Chat
    First launch:  backend URL http://127.0.0.1:8765 and the token from:
                     grep CDC_TOKEN $APP_DIR/backend/.env
    Apple Watch:   host ${IP:-<pi-ip>} (or $(hostname).local), then run: cyberdeck-pair
    Logs:          journalctl -u cyberdeck-backend -f     (installer log: $LOG)
EOF
