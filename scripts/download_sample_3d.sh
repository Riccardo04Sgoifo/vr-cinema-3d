#!/usr/bin/env bash
set -euo pipefail

# Downloads an optional open-licensed (CC-BY 3.0) stereoscopic 3D sample movie:
# Big Buck Bunny (Sunflower 3D Remaster) — 1920x2160 Full Over-Under (1080p per eye, 60fps)
# License: CC-BY 3.0 (Blender Foundation 2008; 3D 60fps Sunflower remaster by Janus B. Kristensen 2013)

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$ROOT_DIR/samples}"
OUT_FILE="$OUT_DIR/Big_Buck_Bunny_3D_Full-OU_1080p_60fps.mp4"
URL="https://download.blender.org/demo/movies/BBB/bbb_sunflower_1080p_60fps_stereo_abl.mp4.zip"

if [[ -f "$OUT_FILE" ]]; then
  echo "[sample] Already downloaded: $OUT_FILE"
  exit 0
fi

mkdir -p "$OUT_DIR"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
ZIP_PATH="$TMP_DIR/bbb_3d.zip"

echo "[sample] Downloading Big Buck Bunny 3D (CC-BY 3.0, ~490 MB) from download.blender.org..."
if command -v curl >/dev/null 2>&1; then
  curl -fL --progress-bar "$URL" -o "$ZIP_PATH"
elif command -v wget >/dev/null 2>&1; then
  wget --show-progress -O "$ZIP_PATH" "$URL"
else
  echo "ERROR: curl or wget is required to download the sample video." >&2
  exit 1
fi

echo "[sample] Extracting stereoscopic 3D video..."
if command -v unzip >/dev/null 2>&1; then
  unzip -q -o "$ZIP_PATH" -d "$TMP_DIR"
elif command -v python3 >/dev/null 2>&1; then
  python3 -m zipfile -e "$ZIP_PATH" "$TMP_DIR"
else
  echo "ERROR: unzip or python3 is required to extract the sample archive." >&2
  exit 1
fi

EXTRACTED="$(find "$TMP_DIR" -maxdepth 2 -type f -name '*.mp4' | head -n 1)"
if [[ -z "$EXTRACTED" || ! -f "$EXTRACTED" ]]; then
  echo "ERROR: Could not locate extracted .mp4 in archive." >&2
  exit 1
fi

mv "$EXTRACTED" "$OUT_FILE"
echo "[sample] Saved: $OUT_FILE"
echo "[sample] Attribution: Big Buck Bunny (CC-BY 3.0, Blender Foundation / Janus B. Kristensen)"
