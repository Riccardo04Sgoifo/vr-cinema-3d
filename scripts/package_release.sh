#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:-1.0.0}"
STAGE_NAME="vr-cinema-3d-v${VERSION}-linux-x86_64"
DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$DIST_DIR/$STAGE_NAME"
ARCHIVE="$DIST_DIR/${STAGE_NAME}.tar.gz"

echo "[package] Building native extension..."
"$ROOT_DIR/native/build.sh"

echo "[package] Staging $STAGE_NAME..."
rm -rf "$STAGE_DIR" "$ARCHIVE"
mkdir -p "$STAGE_DIR/godot_app"

cp -a "$ROOT_DIR/run.sh" \
      "$ROOT_DIR/install.sh" \
      "$ROOT_DIR/uninstall.sh" \
      "$ROOT_DIR/README.md" \
      "$ROOT_DIR/CHANGELOG.md" \
      "$ROOT_DIR/LICENSE" \
      "$ROOT_DIR/native" \
      "$ROOT_DIR/samples" \
      "$STAGE_DIR/"

cp -a "$ROOT_DIR/godot_app/project.godot" \
      "$ROOT_DIR/godot_app/openxr_action_map.tres" \
      "$ROOT_DIR/godot_app/icon.svg" \
      "$ROOT_DIR/godot_app/addons" \
      "$ROOT_DIR/godot_app/scenes" \
      "$ROOT_DIR/godot_app/scripts" \
      "$ROOT_DIR/godot_app/shaders" \
      "$STAGE_DIR/godot_app/"

chmod +x "$STAGE_DIR/run.sh" "$STAGE_DIR/install.sh" "$STAGE_DIR/uninstall.sh" "$STAGE_DIR/native/build.sh"

echo "[package] Creating $ARCHIVE..."
tar -C "$DIST_DIR" -czf "$ARCHIVE" "$STAGE_NAME"
(cd "$DIST_DIR" && sha256sum "$(basename "$ARCHIVE")" > SHA256SUMS.txt)
rm -rf "$STAGE_DIR"

echo "[package] Ready:"
ls -lh "$ARCHIVE" "$DIST_DIR/SHA256SUMS.txt"
cat "$DIST_DIR/SHA256SUMS.txt"
