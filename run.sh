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
  --desktop               Run in desktop preview mode (no VR headset required)
  --no-autostart-steamvr  Do not pre-launch SteamVR when it is the active OpenXR runtime
  --no-nvidia-offload     Do not force NVIDIA Prime offload environment variables
  -v, --version           Show version and exit
  -h, --help              Show this help message and exit

Examples:
  $(basename "$0")
  $(basename "$0") /path/to/movie.Full-SBS.mkv
  $(basename "$0") --desktop /path/to/movie.mkv
EOF
}

ENGINE_ARGS=()
USER_ARGS=()
DESKTOP_MODE=0
NO_NVIDIA_OFFLOAD=0
NO_AUTOSTART_STEAMVR=0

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
      DESKTOP_MODE=1
      ENGINE_ARGS+=(--xr-mode off)
      USER_ARGS+=(--desktop)
      ;;
    --no-nvidia-offload)
      NO_NVIDIA_OFFLOAD=1
      ;;
    --no-autostart-steamvr)
      NO_AUTOSTART_STEAMVR=1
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

# Safely pre-start SteamVR when it is the active OpenXR runtime and not yet running.
# Avoids SteamVR Linux cold-start races (e.g. vrserver dashboard abort when auto-launched by Godot).
ensure_steamvr_ready() {
  local runtime_json=""
  for cand in "${XR_RUNTIME_JSON:-}" \
              "${XDG_CONFIG_HOME:-$HOME/.config}/openxr/1/active_runtime.json" \
              "/etc/xdg/openxr/1/active_runtime.json"; do
    if [[ -n "$cand" && -f "$cand" ]]; then
      runtime_json="$cand"
      break
    fi
  done

  [[ -z "$runtime_json" ]] && return 0
  if ! grep -qiE "VALVE_runtime_is_steamvr|SteamVR|steamxr" "$runtime_json" 2>/dev/null; then
    return 0
  fi

  # Already running? Nothing to wait for.
  if pgrep -x vrserver >/dev/null 2>&1 && pgrep -x vrcompositor >/dev/null 2>&1; then
    return 0
  fi

  echo "[run] SteamVR is not running — starting SteamVR safely before launching VR Cinema 3D..."
  local vrstartup=""
  local lib_path=""
  lib_path="$(grep -oE '"library_path"[[:space:]]*:[[:space:]]*"[^"]+"' "$runtime_json" | head -n 1 | sed -E 's/.*"([^"]+)"$/\1/' || true)"
  if [[ -n "$lib_path" ]]; then
    local derived
    derived="$(dirname "$(dirname "$lib_path")")/vrstartup.sh"
    [[ -x "$derived" ]] && vrstartup="$derived"
  fi
  if [[ -z "$vrstartup" ]]; then
    for cand in "$HOME/.local/share/Steam/steamapps/common/SteamVR/bin/vrstartup.sh" \
                "$HOME/.steam/steam/steamapps/common/SteamVR/bin/vrstartup.sh"; do
      if [[ -x "$cand" ]]; then
        vrstartup="$cand"
        break
      fi
    done
  fi

  if command -v steam >/dev/null 2>&1; then
    nohup steam steam://rungameid/250820 >/dev/null 2>&1 &
  elif [[ -n "$vrstartup" ]]; then
    nohup "$vrstartup" >/dev/null 2>&1 &
  else
    echo "[run] Warning: could not find 'steam' or 'vrstartup.sh'; continuing directly." >&2
    return 0
  fi

  echo "[run] Waiting for SteamVR (vrserver + vrcompositor + vrmonitor)..."
  local waited=0
  local max_ticks=60  # 30 seconds (0.5s each)
  while (( waited < max_ticks )); do
    if pgrep -x vrserver >/dev/null 2>&1 && pgrep -x vrcompositor >/dev/null 2>&1 && pgrep -x vrmonitor >/dev/null 2>&1; then
      echo "[run] SteamVR is up — waiting 2.5s for dashboard & headset init to settle..."
      sleep 2.5
      return 0
    fi
    sleep 0.5
    waited=$((waited + 1))
  done
  echo "[run] Timed out waiting for SteamVR after 30s; launching VR Cinema 3D anyway..." >&2
}

if (( DESKTOP_MODE == 0 && NO_AUTOSTART_STEAMVR == 0 )); then
  ensure_steamvr_ready
fi

# On Wayland desktops, prefer Godot's native Wayland driver in VR mode so the desktop mirror
# avoids XWayland presentation stalls and supports native MAILBOX / clean minimization.
if (( DESKTOP_MODE == 0 )) && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
  ENGINE_ARGS+=(--display-driver wayland)
fi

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
