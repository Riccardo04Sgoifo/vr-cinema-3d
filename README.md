# VR Cinema 3D

A native Linux OpenXR VR 3D movie theater built with **Godot 4.8** and **`libmpv`**.

![VR Cinema 3D Playback](docs/screenshots/cinema_playing.png)

| Cinema & 3D Settings | VR Console, Jellyfin & VR Keyboard |
| --- | --- |
| ![Cinema & 3D](docs/screenshots/cinema_settings.png) | ![VR Keyboard](docs/screenshots/jellyfin_vr_keyboard.png) |

## Features
- **Full-resolution 3D & modern codecs:** Hardware-decoded H.265/HEVC (10-bit HDR), AV1, and H.264 in **Full-SBS**, **Half-SBS**, **Full-OU**, **Half-OU**, and **2D** via OpenXR multiview.
- **3D subtitles:** Floating stereoscopic text (`SRT`/`ASS`/`VTT`) and Blu-ray bitmap (`PGS`) subtitles with adjustable depth, height, and scale.
- **5 procedural auditoriums:** Grand Cinema, Giant Screen, Classic Multiplex, Private VIP, and Optimal Reference with live 16×9 screen-bounce lighting, masking curtains, and view-culled projector beam.
- **Curved VR console + pop-up VR keyboard:** Local library (List & Poster Grid, auto IMDb/Wikipedia metadata), **Jellyfin** (LAN/Tailscale auto-discovery, Quick Connect, OS keyring session storage — passwords are never stored), **YouTube** (`yt-dlp`), and PipeWire/Pulse/ALSA audio device & sync controls.
- **Desktop preview mode:** Runs without a headset (`--desktop`).

## Dependencies

Requires **Linux x86_64**, **Godot 4.8+**, `g++`, `pkg-config`, `libmpv`, `ffmpeg`, `libEGL`, `libGL` (optional: `yt-dlp`, `libsecret`/`secret-tool`).

- **Arch / CachyOS / SteamOS:** `sudo pacman -S godot gcc pkgconf mpv ffmpeg libglvnd yt-dlp libsecret`
- **Ubuntu / Debian:** `sudo apt install g++ pkg-config libmpv-dev libavformat-dev libavcodec-dev libavutil-dev libegl-dev libgl-dev ffmpeg yt-dlp libsecret-tools` *(plus Godot 4.8+)*
- **Fedora:** `sudo dnf install godot gcc-c++ pkgconf-pkg-config mpv-devel ffmpeg-free-devel mesa-libEGL-devel mesa-libGL-devel yt-dlp libsecret`

## Quick Start

```bash
git clone https://github.com/Riccardo04Sgoifo/vr-cinema-3d.git
cd vr-cinema-3d
./run.sh                    # VR mode (auto-builds native libmpv extension)
./run.sh --desktop          # Desktop preview mode
./run.sh /path/to/movie.mkv # Play a file directly
```

Optional desktop menu, `vr-cinema-3d` CLI install, and optional CC-BY 3D sample (*Big Buck Bunny 3D*, 1080p/eye 60fps Full-OU):
```bash
./install.sh                    # Prompts to download optional 3D sample (~490 MB)
./scripts/download_sample_3d.sh # Or download the sample standalone anytime
```

## Controls

| Action | VR | Desktop |
| --- | --- | --- |
| Click / Scroll UI | Trigger / Thumbstick Up-Down | Left Click / Wheel |
| Move Console | Grip (or Header Trigger) | Middle-Drag / Header Drag |
| Toggle Console | `B` / `Y` / `Menu` | `Tab` / `Esc` / `M` |
| Play / Pause | Trackpad Click (`A` / `X`) | `Space` |
| Seek ±10s (UI hidden) | Thumbstick Left / Right | `Left` / `Right` |
| Recenter View | Top bar `⌖ Recenter` or `Grip` + `B`/`Y` | `R` |

## License

MIT — see [LICENSE](LICENSE). Built exclusively on open-source libraries (Godot, `libmpv`, FFmpeg, OpenXR, EGL/OpenGL).
