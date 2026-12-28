#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
GEN_DIR="$SCRIPT_DIR/gen"
OUT_SO="${1:-$ROOT_DIR/godot_app/addons/mpv_cinema/bin/libmpv_cinema.linux.x86_64.so}"

missing_tools=()
for tool in g++ pkg-config; do
  command -v "$tool" >/dev/null 2>&1 || missing_tools+=("$tool")
done

if (( ${#missing_tools[@]} > 0 )); then
  echo "ERROR: Missing build tools: ${missing_tools[*]}" >&2
  echo "  Arch / CachyOS: sudo pacman -S gcc pkgconf" >&2
  echo "  Ubuntu/Debian:  sudo apt install g++ pkg-config" >&2
  echo "  Fedora:         sudo dnf install gcc-c++ pkgconf-pkg-config" >&2
  exit 1
fi

REQ_PKGS=(mpv egl gl libavformat libavcodec libavutil)
missing_pkgs=()
for pkg in "${REQ_PKGS[@]}"; do
  pkg-config --exists "$pkg" 2>/dev/null || missing_pkgs+=("$pkg")
done

if (( ${#missing_pkgs[@]} > 0 )); then
  echo "ERROR: Missing development libraries (pkg-config): ${missing_pkgs[*]}" >&2
  echo "  Arch / CachyOS: sudo pacman -S mpv ffmpeg libglvnd" >&2
  echo "  Ubuntu/Debian:  sudo apt install libmpv-dev libavformat-dev libavcodec-dev libavutil-dev libegl-dev libgl-dev" >&2
  echo "  Fedora:         sudo dnf install mpv-devel ffmpeg-free-devel mesa-libEGL-devel mesa-libGL-devel" >&2
  exit 1
fi

mkdir -p "$GEN_DIR" "$(dirname "$OUT_SO")"

if [[ ! -f "$GEN_DIR/gdextension_interface.h" ]]; then
  echo "[build] Generating gdextension_interface.h from Godot..."
  (cd "$GEN_DIR" && godot --headless --dump-gdextension-interface)
fi

echo "[build] Compiling libmpv_cinema.linux.x86_64.so..."
read -r -a PKG_CFLAGS <<< "$(pkg-config --cflags "${REQ_PKGS[@]}")"
read -r -a PKG_LIBS <<< "$(pkg-config --libs "${REQ_PKGS[@]}")"

g++ -O2 -std=c++17 -Wall -Wextra -Wno-unused-parameter -shared -fPIC \
  -I"$SCRIPT_DIR" \
  "${PKG_CFLAGS[@]}" \
  "$SCRIPT_DIR/mpv_cinema.cpp" \
  "${PKG_LIBS[@]}" -lpthread -ldl \
  -o "$OUT_SO"

echo "[build] Built: $OUT_SO"
ls -lh "$OUT_SO"
