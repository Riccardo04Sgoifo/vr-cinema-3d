#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/vr-cinema-3d"
BIN_DIR="$HOME/.local/bin"
APP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICON_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps"

SAMPLE_CHOICE="ask"
for arg in "$@"; do
  case "$arg" in
    --with-sample) SAMPLE_CHOICE="yes" ;;
    --no-sample)   SAMPLE_CHOICE="no" ;;
  esac
done

rm -rf "$INSTALL_DIR"
mkdir -p "$INSTALL_DIR" "$BIN_DIR" "$APP_DIR" "$ICON_DIR"

if [[ -x "$ROOT_DIR/vr-cinema-3d.x86_64" ]]; then
  echo "[install] Installing standalone VR Cinema 3D (no Godot required) to $INSTALL_DIR..."
  cp -a "$ROOT_DIR/vr-cinema-3d.x86_64" "$ROOT_DIR/run.sh" "$ROOT_DIR/README.md" "$ROOT_DIR/LICENSE" "$INSTALL_DIR/"
  [[ -f "$ROOT_DIR/libmpv_cinema.linux.x86_64.so" ]] && cp -a "$ROOT_DIR/libmpv_cinema.linux.x86_64.so" "$INSTALL_DIR/"
  [[ -f "$ROOT_DIR/uninstall.sh" ]] && cp -a "$ROOT_DIR/uninstall.sh" "$INSTALL_DIR/"
  [[ -d "$ROOT_DIR/native" ]] && cp -a "$ROOT_DIR/native" "$INSTALL_DIR/"
  [[ -f "$ROOT_DIR/icon.svg" ]] && cp -f "$ROOT_DIR/icon.svg" "$ICON_DIR/vr-cinema-3d.svg"
  if [[ -f "$INSTALL_DIR/libmpv_cinema.linux.x86_64.so" ]] && command -v ldd >/dev/null 2>&1 && ldd "$INSTALL_DIR/libmpv_cinema.linux.x86_64.so" 2>/dev/null | grep -q "not found"; then
    echo "[install] Adapting native libmpv extension to your system libraries..."
    "$INSTALL_DIR/native/build.sh" "$INSTALL_DIR/libmpv_cinema.linux.x86_64.so"
  fi
else
  echo "[install] Building native libmpv GDExtension..."
  "$ROOT_DIR/native/build.sh"

  echo "[install] Installing VR Cinema 3D (source mode) to $INSTALL_DIR..."
  cp -a "$ROOT_DIR/run.sh" "$ROOT_DIR/README.md" "$ROOT_DIR/LICENSE" "$INSTALL_DIR/"
  [[ -f "$ROOT_DIR/uninstall.sh" ]] && cp -a "$ROOT_DIR/uninstall.sh" "$INSTALL_DIR/"
  cp -a "$ROOT_DIR/native" "$INSTALL_DIR/"
  mkdir -p "$INSTALL_DIR/godot_app"
  cp -a "$ROOT_DIR/godot_app/project.godot" \
        "$ROOT_DIR/godot_app/openxr_action_map.tres" \
        "$ROOT_DIR/godot_app/icon.svg" \
        "$ROOT_DIR/godot_app/addons" \
        "$ROOT_DIR/godot_app/scenes" \
        "$ROOT_DIR/godot_app/scripts" \
        "$ROOT_DIR/godot_app/shaders" \
        "$INSTALL_DIR/godot_app/"
  cp -f "$INSTALL_DIR/godot_app/icon.svg" "$ICON_DIR/vr-cinema-3d.svg"
fi

if [[ -d "$ROOT_DIR/samples" ]]; then
  cp -a "$ROOT_DIR/samples" "$INSTALL_DIR/"
fi
if [[ -f "$ROOT_DIR/scripts/download_sample_3d.sh" ]]; then
  mkdir -p "$INSTALL_DIR/scripts"
  cp -a "$ROOT_DIR/scripts/download_sample_3d.sh" "$INSTALL_DIR/scripts/"
  chmod +x "$INSTALL_DIR/scripts/download_sample_3d.sh"
fi

chmod +x "$INSTALL_DIR/run.sh"
[[ -f "$INSTALL_DIR/native/build.sh" ]] && chmod +x "$INSTALL_DIR/native/build.sh"
ln -sfn "$INSTALL_DIR/run.sh" "$BIN_DIR/vr-cinema-3d"

cat > "$APP_DIR/vr-cinema-3d.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=VR Cinema 3D
GenericName=VR 3D Movie Theater
Comment=Native Linux OpenXR VR 3D movie theater powered by Godot and libmpv
Exec=$BIN_DIR/vr-cinema-3d %f
Icon=vr-cinema-3d
Terminal=false
Categories=AudioVideo;Video;Player;
Keywords=VR;OpenXR;3D;SBS;Cinema;Movie;Jellyfin;mpv;
MimeType=video/x-matroska;video/mp4;video/webm;video/quicktime;video/x-msvideo;video/mpeg;video/mp2t;
StartupNotify=true
EOF

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APP_DIR" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor" >/dev/null 2>&1 || true
fi

echo ""
echo "[install] Done!"
echo "  CLI launcher:  $BIN_DIR/vr-cinema-3d"
echo "  Desktop entry: $APP_DIR/vr-cinema-3d.desktop"
if [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
  echo "  Note: add '$BIN_DIR' to your PATH to run 'vr-cinema-3d' from any terminal."
fi

if [[ -x "$INSTALL_DIR/scripts/download_sample_3d.sh" ]]; then
  if [[ "$SAMPLE_CHOICE" == "ask" && -t 0 ]]; then
    echo ""
    read -r -p "Download optional CC-BY 3D sample movie (Big Buck Bunny 3D, 1080p/eye 60fps Full-OU, ~490 MB)? [y/N] " reply
    if [[ "$reply" =~ ^[Yy]$ ]]; then
      SAMPLE_CHOICE="yes"
    fi
  fi
  if [[ "$SAMPLE_CHOICE" == "yes" ]]; then
    "$INSTALL_DIR/scripts/download_sample_3d.sh" "$INSTALL_DIR/samples"
  fi
fi
