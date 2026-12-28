#!/usr/bin/env bash
set -euo pipefail

INSTALL_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/vr-cinema-3d"
BIN_LINK="$HOME/.local/bin/vr-cinema-3d"
DESKTOP_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/applications/vr-cinema-3d.desktop"
ICON_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps/vr-cinema-3d.svg"
USERDATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/VR Cinema 3D"

rm -rf "$INSTALL_DIR" "$BIN_LINK" "$DESKTOP_FILE" "$ICON_FILE"

if [[ "${1:-}" == "--purge" ]]; then
  rm -rf "$USERDATA_DIR"
  echo "[uninstall] Removed VR Cinema 3D and user settings/caches."
else
  echo "[uninstall] Removed VR Cinema 3D (kept user settings in '$USERDATA_DIR'; pass --purge to remove)."
fi

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "${XDG_DATA_HOME:-$HOME/.local/share}/applications" >/dev/null 2>&1 || true
fi
