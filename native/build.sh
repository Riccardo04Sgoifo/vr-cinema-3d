#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
GEN_DIR="$SCRIPT_DIR/gen"
OUT_SO="$ROOT_DIR/godot_app/addons/mpv_cinema/bin/libmpv_cinema.linux.x86_64.so"

mkdir -p "$GEN_DIR" "$(dirname "$OUT_SO")"

if [[ ! -f "$GEN_DIR/gdextension_interface.h" ]]; then
  echo "[build] Generating gdextension_interface.h from Godot..."
  (cd "$GEN_DIR" && godot --headless --dump-gdextension-interface)
fi

echo "[build] Compiling libmpv_cinema.linux.x86_64.so..."
read -r -a PKG_CFLAGS <<< "$(pkg-config --cflags mpv egl gl libavformat libavcodec libavutil)"
read -r -a PKG_LIBS <<< "$(pkg-config --libs mpv egl gl libavformat libavcodec libavutil)"

g++ -O2 -std=c++17 -Wall -Wextra -Wno-unused-parameter -shared -fPIC \
  -I"$SCRIPT_DIR" \
  "${PKG_CFLAGS[@]}" \
  "$SCRIPT_DIR/mpv_cinema.cpp" \
  "${PKG_LIBS[@]}" -lpthread -ldl \
  -o "$OUT_SO"

echo "[build] Built: $OUT_SO"
ls -lh "$OUT_SO"
