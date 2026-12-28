# VR Cinema 3D

A native Linux OpenXR VR 3D movie theater.

![VR Cinema 3D Playback](docs/screenshots/cinema_playing.png)

| Cinema & 3D Settings | VR Console, Jellyfin & VR Keyboard |
| --- | --- |
| ![Cinema & 3D](docs/screenshots/cinema_settings.png) | ![VR Keyboard](docs/screenshots/jellyfin_vr_keyboard.png) |

## Features
- **Full-resolution 3D & modern codecs:** Hardware-decoded H.265/HEVC (10-bit HDR), AV1, and H.264 in **Full-SBS**, **Half-SBS**, **Full-OU**, **Half-OU**, and **2D**.
- **3D subtitles:** Floating stereoscopic text (`SRT`/`ASS`/`VTT`) and Blu-ray bitmap (`PGS`) subtitles with adjustable depth, height, and scale.
- **5 auditoriums:** Grand Cinema, Giant Screen, Classic Multiplex, Private VIP, and Optimal Reference with live screen-bounce lighting, masking curtains, and a projector beam.
- **Local, Jellyfin & YouTube playback:** Browse local folders (List & Poster Grid with automatic metadata), connect to **Jellyfin** (LAN/Tailscale discovery, Quick Connect, OS keyring login), or stream **YouTube** (`yt-dlp`).
- **VR console & audio controls:** Curved VR interface with pop-up keyboard, audio output picker (PipeWire/PulseAudio/ALSA), track selection, and sync delay.
- **Desktop preview mode:** Runs without a headset (`--desktop`).

## Quick Start

Download `vr-cinema-3d-v*-linux-x86_64.tar.gz` from [Releases](https://github.com/Riccardo04Sgoifo/vr-cinema-3d/releases), extract it, and run:

```bash
./run.sh                    # Launch in VR (OpenXR)
./run.sh --desktop          # Desktop preview mode (no headset)
./run.sh /path/to/movie.mkv # Play a file directly
./install.sh                # Optional: install app menu launcher & CLI command
```

### Dependencies

Requires `mpv` and `ffmpeg` (optional: `yt-dlp` for YouTube, `libsecret` for Jellyfin keyring login):
- **Arch:** `sudo pacman -S mpv ffmpeg libglvnd yt-dlp libsecret`
- **Ubuntu / Debian:** `sudo apt install libmpv2 ffmpeg yt-dlp libsecret-tools`
- **Fedora:** `sudo dnf install mpv-libs ffmpeg-free yt-dlp libsecret`

## Controls

| Action | VR | Desktop |
| --- | --- | --- |
| Click / Scroll UI | Trigger / Thumbstick Up-Down | Left Click / Wheel |
| Move Console | Grip (or Header Trigger) | Middle-Drag / Header Drag |
| Toggle Console | `B` / `Y` / `Menu` | `Tab` / `Esc` / `M` |
| Play / Pause | Trackpad Click (`A` / `X`) | `Space` |
| Seek ±10s (UI hidden) | Thumbstick Left / Right | `Left` / `Right` |
| Recenter View | Top bar `⌖ Recenter` or `Grip` + `B`/`Y` | `R` |

## Building from Source

Requires **Godot 4.8+**, `g++`, `pkg-config`, and development headers for `mpv`, `ffmpeg`, `egl`, and `gl`. Clone the repository and run `./run.sh` to build the native `libmpv` extension and launch.

## License

MIT — see [LICENSE](LICENSE).
