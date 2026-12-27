#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SO_PATH="$ROOT_DIR/godot_app/addons/mpv_cinema/bin/libmpv_cinema.linux.x86_64.so"
SRC_PATH="$ROOT_DIR/native/mpv_cinema.cpp"

if ! command -v godot >/dev/null 2>&1; then
  echo "ERROR: godot (4.8+) not found in PATH." >&2
  exit 1
fi

# Auto-build native libmpv GDExtension if missing or source updated
if [[ ! -f "$SO_PATH" || "$SRC_PATH" -nt "$SO_PATH" ]]; then
  echo "[run] Building native libmpv GDExtension..."
  "$ROOT_DIR/native/build.sh"
fi

ENGINE_ARGS=()
USER_ARGS=()

for arg in "$@"; do
  case "$arg" in
    --desktop)
      ENGINE_ARGS+=(--xr-mode off)
      USER_ARGS+=(--desktop)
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

# Force discrete NVIDIA GPU on hybrid Optimus laptops so SteamVR & Godot don't fall back to Intel Iris Xe
if [[ -f /usr/share/glvnd/egl_vendor.d/10_nvidia.json ]] || command -v nvidia-smi >/dev/null 2>&1; then
  export __NV_PRIME_RENDER_OFFLOAD=1
  export __VK_LAYER_NV_optimus=NVIDIA_only
  export __GLX_VENDOR_LIBRARY_NAME=nvidia
fi

exec godot "${ENGINE_ARGS[@]}" --path "$ROOT_DIR/godot_app" -- "${USER_ARGS[@]}"
