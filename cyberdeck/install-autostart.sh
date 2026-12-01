#!/usr/bin/env bash
# Make Craft Companion start full-screen when the cyberdeck's Raspberry Pi logs in,
# and put a launcher on the desktop.
#
# Run this ON THE PI (not on your laptop):
#   bash cyberdeck/install-autostart.sh                 # find the app automatically
#   bash cyberdeck/install-autostart.sh /path/to/app    # or say exactly where it is
#
# Undo:
#   bash cyberdeck/install-autostart.sh --remove
set -euo pipefail

NAME="craft-companion"
AUTOSTART_DIR="$HOME/.config/autostart"
AUTOSTART_FILE="$AUTOSTART_DIR/$NAME.desktop"
DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"
DESKTOP_FILE="$DESKTOP_DIR/$NAME.desktop"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "${1:-}" == "--remove" ]]; then
  rm -f "$AUTOSTART_FILE" "$DESKTOP_FILE"
  echo "Removed autostart entry and desktop launcher."
  exit 0
fi

find_app() {
  # 1. installed from a .deb / on the PATH
  for cmd in craft-companion "Craft Companion" tauri-sveltekit-sqlite; do
    if command -v "$cmd" >/dev/null 2>&1; then
      command -v "$cmd"
      return 0
    fi
  done
  # 2. built in this repo with `npm run tauri build`
  for f in \
    "$REPO_DIR/src-tauri/target/release/tauri-sveltekit-sqlite" \
    "$REPO_DIR/src-tauri/target/release/craft-companion"; do
    if [[ -x "$f" ]]; then
      echo "$f"
      return 0
    fi
  done
  # 3. an AppImage in the home folder or Downloads
  local appimage
  appimage="$(find "$HOME" "$HOME/Downloads" -maxdepth 1 -iname '*craft*companion*.AppImage' 2>/dev/null | head -n 1 || true)"
  if [[ -n "$appimage" ]]; then
    echo "$appimage"
    return 0
  fi
  return 1
}

if [[ $# -ge 1 ]]; then
  APP="$(realpath "$1")"
else
  if ! APP="$(find_app)"; then
    echo "Could not find the Craft Companion app."
    echo "Run again with its path, e.g.:"
    echo "  bash cyberdeck/install-autostart.sh ~/craft-companion/src-tauri/target/release/tauri-sveltekit-sqlite"
    exit 1
  fi
fi

if [[ ! -x "$APP" ]]; then
  echo "Found $APP but it is not executable. Fixing that..."
  chmod +x "$APP"
fi

ICON="$REPO_DIR/src-tauri/icons/128x128.png"

write_entry() {
  local file="$1"
  mkdir -p "$(dirname "$file")"
  cat >"$file" <<EOF
[Desktop Entry]
Type=Application
Name=Craft Companion
Comment=Craft organisation and row counter
Exec="$APP" --fullscreen
Icon=$ICON
Terminal=false
Categories=Utility;
X-GNOME-Autostart-enabled=true
EOF
  chmod +x "$file"
}

write_entry "$AUTOSTART_FILE"
write_entry "$DESKTOP_FILE"
# Mark the desktop launcher as trusted so it opens without the "Execute?" question
gio set "$DESKTOP_FILE" metadata::trusted true 2>/dev/null || true

echo "App:              $APP"
echo "Autostart entry:  $AUTOSTART_FILE"
echo "Desktop launcher: $DESKTOP_FILE"
echo
echo "Done. Reboot (or log out and in) and Craft Companion opens full-screen."
echo "F11 switches full-screen on/off. To undo: bash cyberdeck/install-autostart.sh --remove"
