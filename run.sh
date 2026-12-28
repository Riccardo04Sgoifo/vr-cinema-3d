#!/usr/bin/env bash
set -euo pipefail

VERSION="1.0.0"
ROOT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
STANDALONE_BIN="$ROOT_DIR/vr-cinema-3d.x86_64"
SRC_PATH="$ROOT_DIR/native/mpv_cinema.cpp"

usage() {
  cat <<EOF
VR Cinema 3D v${VERSION} — Native Linux OpenXR + libmpv 3D Cinema

Usage:
  $(basename "$0") [OPTIONS] [MOVIE_FILE]

Options:
  --desktop             Run in desktop preview mode (no VR headset required)
  --no-nvidia-offload   Do not force NVIDIA Prime offload environment variables
  -v, --version         Show version and exit
  -h, --help            Show this help message and exit

Examples:
  $(basename "$0")
  $(basename "$0") /path/to/movie.Full-SBS.mkv
  $(basename "$0") --desktop /path/to/movie.mkv
EOF
}

ENGINE_ARGS=()
USER_ARGS=()
NO_NVIDIA_OFFLOAD=0

while (( $# > 0 )); do
  arg="$1"
  shift
  case "$arg" in
    -h|--help)
      usage
      exit 0
      ;;
    -v|--version)
      echo "VR Cinema 3D v${VERSION}"
      exit 0
      ;;
    --desktop)
      ENGINE_ARGS+=(--xr-mode off)
      USER_ARGS+=(--desktop)
      ;;
    --no-nvidia-offload)
      NO_NVIDIA_OFFLOAD=1
      ;;
    --capture-shots)
      if (( $# == 0 )); then
        echo "[run] --capture-shots requires a directory argument" >&2
        exit 1
      fi
      USER_ARGS+=(--capture-shots "$1")
      shift
      ;;
    -*)
      USER_ARGS+=("$arg")
      ;;
    *)
      if [[ -f "$arg" ]]; then
        ABS_FILE="$(realpath "$arg")"
        USER_ARGS+=(--file "$ABS_FILE")
      else
        echo "[run] File not found: $arg" >&2
        exit 1
      fi
      ;;
  esac
done

# Prefer discrete NVIDIA GPU on hybrid Optimus laptops so SteamVR & Vulkan don't fall back to iGPU
if (( NO_NVIDIA_OFFLOAD == 0 )); then
  if [[ -f /usr/share/glvnd/egl_vendor.d/10_nvidia.json ]] || command -v nvidia-smi >/dev/null 2>&1; then
    export __NV_PRIME_RENDER_OFFLOAD=1
    export __VK_LAYER_NV_optimus=NVIDIA_only
    export __GLX_VENDOR_LIBRARY_NAME=nvidia
  fi
fi

# Mode 1: Standalone exported binary (ZERO Godot installation required!)
if [[ -x "$STANDALONE_BIN" ]]; then
  SO_PATH="$ROOT_DIR/libmpv_cinema.linux.x86_64.so"
  if [[ ! -f "$SO_PATH" ]] || (command -v ldd >/dev/null 2>&1 && ldd "$SO_PATH" 2>/dev/null | grep -q "not found"); then
    if [[ -x "$ROOT_DIR/native/build.sh" ]]; then
      echo "[run] Building native libmpv extension for your system libraries..."
      "$ROOT_DIR/native/build.sh" "$SO_PATH"
    fi
  fi
  exec "$STANDALONE_BIN" "${ENGINE_ARGS[@]}" -- "${USER_ARGS[@]}"
fi

# Mode 2: Source checkout (requires Godot 4.8+)
SO_PATH="$ROOT_DIR/godot_app/addons/mpv_cinema/bin/libmpv_cinema.linux.x86_64.so"
GODOT_BIN="${GODOT_BIN:-}"
if [[ -z "$GODOT_BIN" ]]; then
  for cand in godot godot4; do
    if command -v "$cand" >/dev/null 2>&1; then
      GODOT_BIN="$cand"
      break
    fi
  done
fi

if [[ -z "$GODOT_BIN" ]]; then
  echo "ERROR: Godot 4.8+ not found in PATH (or download the standalone binary release)." >&2
  exit 1
fi

if [[ ! -f "$SO_PATH" || "$SRC_PATH" -nt "$SO_PATH" ]]; then
  echo "[run] Building native libmpv GDExtension..."
  "$ROOT_DIR/native/build.sh" "$SO_PATH"
fi

exec "$GODOT_BIN" "${ENGINE_ARGS[@]}" --path "$ROOT_DIR/godot_app" -- "${USER_ARGS[@]}"
