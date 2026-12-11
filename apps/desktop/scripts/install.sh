#!/usr/bin/env bash
# Installs Cyberdeck Chat for the current user on Raspberry Pi OS (64-bit).
# Run from inside the unpacked folder:  ./install.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/.local/share/cyberdeck-chat"
APPS="$HOME/.local/share/applications"
BIN="$HOME/.local/bin"

if [ "$(uname -m)" != "aarch64" ]; then
  echo "This build is for 64-bit ARM (Raspberry Pi OS 64-bit). This machine is $(uname -m)." >&2
  exit 1
fi

echo "Copying app to $DEST"
rm -rf "$DEST"
mkdir -p "$DEST" "$APPS" "$BIN"
cp -a "$HERE/." "$DEST/"

# Chromium's sandbox helper must be owned by root to work. This is the one step that needs sudo.
if [ -f "$DEST/chrome-sandbox" ]; then
  echo "Setting up the Chromium sandbox helper (asks for your password once)"
  sudo chown root:root "$DEST/chrome-sandbox"
  sudo chmod 4755 "$DEST/chrome-sandbox"
fi

ln -sf "$DEST/cyberdeck-chat" "$BIN/cyberdeck-chat"

cat > "$APPS/cyberdeck-chat.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Cyberdeck Chat
Comment=Chat with the AI running on this cyberdeck
Exec=$DEST/cyberdeck-chat --ozone-platform-hint=auto %U
Icon=$DEST/cyberdeck-chat.png
Terminal=false
Categories=Utility;Chat;
StartupWMClass=cyberdeck-chat
EOF
command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" || true

echo
echo "Installed. Open it from the menu (Accessories > Cyberdeck Chat) or run: cyberdeck-chat"
echo "Full screen on a small display:   cyberdeck-chat --fullscreen"
