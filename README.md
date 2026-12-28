# VR Cinema 3D

**A native Linux OpenXR VR 3D movie theater powered by Godot 4.8 and `libmpv`.**

Built specifically for Linux VR users who want full-resolution 3D movie playback (H.265/HEVC 10-bit HDR, Full-SBS, Blu-ray PGS 3D subtitles, dynamic screen-bounce lighting, and Jellyfin/YouTube streaming) without Proton hacks, VRChat world lag, or broken Windows-only apps.

![Dolby Cinema Playback with Dynamic Screen Bounce and 3D Subtitles](docs/screenshots/dolby_playing.png)

---

## Screenshots

| Cinema & 3D Controls (5 Auditoriums) | Curved VR Console, Jellyfin LAN Discovery & VR Keyboard |
| --- | --- |
| ![Cinema & 3D Tab](docs/screenshots/cinema_settings.png) | ![Jellyfin & VR Keyboard](docs/screenshots/jellyfin_vr_keyboard.png) |

---

## Features

- **Hardware-Accelerated `libmpv` Video Engine**
  - Plays **H.265 / HEVC (8-bit & 10-bit HDR)**, **AV1**, **H.264**, and virtually any container (`MKV`, `MP4`, `MOV`, `WEBM`, `TS`, `M2TS`, `AVI`) via a self-contained C++17 `libmpv` + FFmpeg GDExtension.
  - Headless EGL decode → GPU planar YUV420 conversion → triple-buffered Vulkan `Texture2DRD` upload for smooth 90 Hz VR playback with HDR spline tone-mapping.
- **Full-Resolution Stereoscopic 3D & 3D Subtitles**
  - OpenXR multiview `VIEW_INDEX` per-eye shader supporting **Full-SBS**, **Half-SBS**, **Full-OU**, **Half-OU**, and **2D**, with automatic filename & `ffprobe` format detection and eye-swap.
  - Floating stereoscopic **3D subtitles** for both text (`SRT`/`ASS`/`VTT`) and **Blu-ray bitmap (`PGS`)** tracks (threaded FFmpeg decode), with live **Depth**, **Height**, **Scale**, and 1-click **CC ON/OFF**.
- **5 Real-World Procedural Cinema Auditoriums**
  - **Dolby Cinema** (23° rake, 153 seats), **IMAX GT** (28° rake, 150 seats), **Classic Multiplex** (19° + balcony, 147 seats), **Private VIP** (13°, 35 seats), and **Optimal Reference** (16°, 105 seats).
  - Live 16×9 analytic screen-bounce radiosity shader with ring-free dithering, rough fabric/carpet/acoustic wall textures, sliding velvet masking curtains, auto-dimming house lights, and a view-culled volumetric rear projector beam.
- **Curved 3D VR Console + Pop-Up VR Keyboard**
  - Single-active-hand laser pointer with always-on-top cursor, grab-and-drag repositioning, smooth analog joystick scrolling, and a built-in **Pop-Up VR Keyboard** with mid-string cursor editing (`◀`/`▶`), Shift, Symbols (`?123`), password reveal toggle, and quick LAN/URL chips.
  - Native OpenXR controller profiles for **WMR (`holographic_controller` / Oasis Driver)**, **HP Reverb G2**, **Meta/Oculus Touch**, **Valve Index**, **HTC Vive**, and **Pico 4**.
- **Local Library, Jellyfin (10.9–12.x), and YouTube**
  - **Local Library:** List & 4-column Poster Grid views, non-freezing threaded folder scanning, smart `Subfolders` grouping (hoists single-movie folders, groups multi-episode TV folders), pinned Quick Places, and public IMDb + Wikipedia metadata with strict TV series matching, season/episode tags, and verified-metadata-first sorting.
  - **Jellyfin:** Automatic **LAN & Tailscale server discovery** (UDP `7359` + TCP `8096`/`8920`), **Quick Connect** password-free VR sign-in, encrypted Linux OS keyring session storage, and full-resolution direct streaming via HTTP headers.
  - **YouTube:** Search or paste URLs via `yt-dlp` directly onto the big screen.
- **Audio Engine Controls**
  - PipeWire / PulseAudio / ALSA output device switcher, 0–150% volume, **Dialogue Boost** (dynamic range compression), channel downmix (`Auto`, `Stereo (VR)`, `5.1`, `7.1`), Bluetooth/VR audio sync delay (`±500 ms`), and track selection.
- **Desktop Preview Mode**
  - Works without a headset (`--desktop`) with resizable window, right-drag look, and Left/Right/Anaglyph/Raw 3D preview modes.

---

## Supported OpenXR Runtimes

Tested with **SteamVR/OpenXR** (including **Oasis Driver for Windows Mixed Reality**), and compatible with standard Linux OpenXR runtimes including **Monado**, **WiVRn**, and **ALVR**.

---

## Requirements

- **Linux x86_64** (Wayland or X11)
- **Godot 4.8+** (`godot` or `godot4` in `PATH`, or set `GODOT_BIN=/path/to/godot`)
- **Build & runtime libraries:** `g++`, `pkg-config`, `libmpv`, `ffmpeg` (`libavformat`, `libavcodec`, `libavutil`, `ffprobe`), `libEGL`, `libGL`
- **Optional:**
  - `yt-dlp` — YouTube search & streaming
  - `libsecret` (`secret-tool`) — encrypted OS keyring storage for Jellyfin sessions (KDE Wallet / GNOME Keyring)

### Install Dependencies

#### Arch / CachyOS / SteamOS
```bash
sudo pacman -S godot gcc pkgconf mpv ffmpeg libglvnd yt-dlp libsecret
```

#### Ubuntu / Debian
```bash
sudo apt install g++ pkg-config libmpv-dev libavformat-dev libavcodec-dev libavutil-dev libegl-dev libgl-dev ffmpeg yt-dlp libsecret-tools
```
*(Install Godot 4.8+ from [godotengine.org](https://godotengine.org/download/linux/) if your distro packages an older version.)*

#### Fedora
```bash
sudo dnf install godot gcc-c++ pkgconf-pkg-config mpv-devel ffmpeg-free-devel mesa-libEGL-devel mesa-libGL-devel yt-dlp libsecret
```

#### openSUSE Tumbleweed
```bash
sudo zypper install godot gcc-c++ pkgconf-pkg-config mpv-devel ffmpeg-7-libavformat-devel ffmpeg-7-libavcodec-devel ffmpeg-7-libavutil-devel Mesa-libEGL-devel Mesa-libGL-devel yt-dlp libsecret-tools
```

---

## Installation & Quick Start

### Option 1: Run Directly from Checkout
```bash
git clone https://github.com/Riccardo04Sgoifo/vr-cinema-3d.git
cd vr-cinema-3d
./run.sh
```
`run.sh` automatically compiles the native `libmpv` extension on first run.

### Option 2: Install Desktop Launcher & CLI (`vr-cinema-3d`)
```bash
./install.sh
```
This builds the native extension, installs to `~/.local/share/vr-cinema-3d`, adds `~/.local/bin/vr-cinema-3d`, and registers a `.desktop` entry so you can launch **VR Cinema 3D** from your application menu or right-click any video file → **Open With → VR Cinema 3D**.

To uninstall later:
```bash
./uninstall.sh           # keeps your watch history & settings
./uninstall.sh --purge   # removes settings & caches too
```

### Usage Examples
```bash
./run.sh                              # Launch in VR (OpenXR)
./run.sh /path/to/movie.Full-SBS.mkv  # Launch VR directly into a movie
./run.sh --desktop                    # Desktop preview mode (no headset)
./run.sh --desktop /path/to/movie.mkv # Desktop preview with a movie
./run.sh --help                       # CLI options
```

---

## Controls

| Action | VR Controller | Desktop |
| --- | --- | --- |
| Point & Click UI | Trigger (press other hand's trigger/grip to switch active laser) | Left Click |
| Scroll Library / Lists | Thumbstick Up/Down (menu open) | Mouse Wheel |
| Move Console | Grip (or Trigger on top header) + Thumbstick for depth | Middle-Drag or Left-Drag Header |
| Show / Hide Console | `B` / `Y` or `Menu` | `Tab` / `Esc` / `M` |
| Play / Pause | Trackpad Click (or `A` / `X`) | `Space` |
| Seek ±10s (UI hidden) | Thumbstick Left/Right | `Left` / `Right` |
| Volume ±5% | Console bar / Audio tab | `Up` / `Down` |
| Recenter View | Top bar `⌖ Recenter` or Hold `Grip` + `B`/`Y` | `R` |
| Look Around | Headset tracking | Right-Mouse Drag |

---

## Security & Privacy

- **Jellyfin passwords are never stored** anywhere on disk or in memory after authentication — the password box is wiped immediately upon clicking **Connect**.
- **Password-free VR login:** Supports Jellyfin **Quick Connect** (`⚡ Quick`), so your password never even needs to be typed inside VR.
- **Encrypted OS Keyring:** Revocable Jellyfin session tokens are stored exclusively via `secret-tool` (KDE Wallet / GNOME Keyring) piped over `stdin` (never passed in CLI arguments or written to `cinema_settings.json`). If no keyring daemon is available, sessions stay in RAM only.
- **Header-only streaming auth:** Jellyfin video streams and posters authenticate via HTTP `Authorization` / `X-Emby-Token` headers (never `?api_key=` in URLs or logs).

---

## Troubleshooting

- **Hybrid NVIDIA Optimus laptops:** `run.sh` automatically sets `__NV_PRIME_RENDER_OFFLOAD=1` when an NVIDIA driver is detected so SteamVR and Godot render on the discrete GPU. Pass `--no-nvidia-offload` to disable this.
- **No VR headset connected:** Run `./run.sh --desktop` to test and configure everything on your monitor.
- **Rebuilding the native `libmpv` extension manually:**
  ```bash
  ./native/build.sh
  ```
- **Headless playback verification:**
  ```bash
  godot --headless --xr-mode off --path godot_app --script res://scripts/verify_player.gd
  ```
- **Creating a distributable release tarball:**
  ```bash
  ./scripts/package_release.sh 1.0.0
  ```

---

## Project Layout

```text
vr-cinema-3d/
├── run.sh                           # Auto-build & launch wrapper (VR + --desktop)
├── install.sh / uninstall.sh        # XDG desktop entry + CLI installer
├── native/
│   ├── mpv_cinema.cpp               # C++17 libmpv + EGL + FFmpeg PGS GDExtension
│   └── build.sh                     # Compiles libmpv_cinema.linux.x86_64.so
├── godot_app/
│   ├── project.godot                # Godot 4.8 OpenXR Forward Mobile project
│   ├── openxr_action_map.tres       # WMR / HP G2 / Touch / Index / Vive / Pico bindings
│   ├── icon.svg                     # Application icon
│   ├── addons/mpv_cinema/           # GDExtension manifest & compiled binary output
│   ├── scenes/main.tscn             # Entry scene
│   ├── shaders/                     # Multiview 3D screen, bounce lighting, projector beam
│   └── scripts/                     # main, vr_rig, cinema_hall, console_ui, vr_keyboard,
│                                    # media_metadata, online_metadata, jellyfin_client, youtube_client
├── scripts/package_release.sh       # Builds dist/vr-cinema-3d-v<ver>-linux-x86_64.tar.gz
├── docs/screenshots/                # README showcase renders
└── samples/test_h265_full_sbs.mkv   # Tiny HEVC Full-SBS verification clip
```

## License

MIT — see [LICENSE](LICENSE). Contributions welcome (see [CONTRIBUTING.md](CONTRIBUTING.md)).
