# VR Cinema 3D

A high-performance native Linux OpenXR VR 3D movie theater built with **Godot 4.8 (Forward Mobile / OpenXR)** and a custom **C++17 `libmpv` + FFmpeg GDExtension**.

Designed as a fast, crisp, zero-bloat Linux alternative to Bigscreen / VRChat movie worlds with full-resolution 3D playback, real-world theater acoustics/geometry, live screen-bounce lighting, YouTube & Jellyfin streaming, and an ergonomic curved VR console.

## Features

- **Hardware-Accelerated `libmpv` Video Engine (H.265 / HEVC 10-bit HDR, AV1, H.264)**
  - Headless EGL OpenGL decode -> GPU YUV420 planar transfer -> triple-buffered Vulkan `Texture2DRD` upload for stutter-free 90 Hz VR playback.
  - Automatic HDR spline tone-mapping, PipeWire / PulseAudio / ALSA output device selector, audio delay sync, Dialogue Boost (night mode), and channel downmix (`Auto`, `Stereo`, `5.1`, `7.1`).
- **Full-Resolution Stereoscopic 3D & 3D Subtitles**
  - OpenXR multiview `VIEW_INDEX` per-eye shader supporting **Full-SBS**, **Half-SBS**, **Full-OU**, **Half-OU**, and **2D**, with automatic filename & `ffprobe` format detection and eye-swap.
  - Floating stereoscopic 3D subtitles for both text tracks (`SRT`/`ASS`/`VTT`) and Blu-ray bitmap tracks (`PGS` via threaded FFmpeg decode), with adjustable **Depth**, **Height**, **Scale**, and 1-click **CC ON/OFF**.
- **5 Real-World Procedural Cinema Auditoriums**
  - **Dolby Cinema** (23° rake, 153 seats), **IMAX GT** (28° rake, 150 seats), **Classic Multiplex** (19° + balcony, 147 seats), **Private VIP** (13°, 35 seats), and **Optimal Reference** (16°, 105 seats).
  - Live 16×9 analytic screen-bounce radiosity shader with ring-free dithering, rough fabric/carpet/acoustic wall textures, sliding velvet masking curtains, auto-dimming house lights, and a view-culled volumetric rear projector beam.
- **Curved Translucent 3D VR Console + Pop-Up VR Keyboard**
  - Single-active-hand laser pointer (inactive hand stays off until you press its trigger/grip), grab-and-drag repositioning, smooth analog joystick scrolling, and a built-in **Pop-Up VR On-Screen Keyboard** for all text fields.
  - **Local Library**: List & 4-column Poster Grid views, non-freezing threaded directory scanning + incremental loading, smart `Subfolders` mode (hoists single-movie folders, groups multi-episode TV folders), pinned Quick Places, strict IMDb + Wikipedia movie & TV series metadata matching (unverified items stay clean; verified metadata sorted to top by default).
  - **Jellyfin Client + LAN Auto-Discovery**: Scans local subnets automatically (UDP port `7359` broadcast + fast LAN probe on ports `8096`/`8920`) and streams full-resolution video directly into `libmpv`.
  - **YouTube Streaming**: Search or paste URLs via `yt-dlp` directly onto the cinema screen.
- **Desktop Preview Mode**: Works without a headset (`--desktop`), with resizable window, right-drag camera look, Left/Right/Anaglyph/Raw 3D preview modes, and direct mouse/keyboard input.

## Requirements (Linux)

- **Godot 4.8+** (`godot` in `PATH`)
- **Build tools & libraries** (for auto-building the native `libmpv` extension):
  - `g++`, `pkg-config`, `libmpv`, `ffmpeg` (`libavformat`, `libavcodec`, `libavutil`, `libswscale`, `ffprobe`), `libEGL`, `libGL`
- **Optional**:
  - OpenXR runtime (SteamVR, Monado, WiVRn, Oasis Driver for WMR)
  - `yt-dlp` (for YouTube search & streaming)

### Arch / CachyOS
```bash
sudo pacman -S godot gcc pkgconf mpv ffmpeg libglvnd yt-dlp
```

### Ubuntu / Debian
```bash
sudo apt install g++ pkg-config libmpv-dev libavformat-dev libavcodec-dev libavutil-dev libswscale-dev libegl-dev libgl-dev ffmpeg yt-dlp
```

## Quick Start

### VR Mode (OpenXR / SteamVR)
Start your OpenXR runtime (e.g. SteamVR), then run:
```bash
./run.sh
```
Or launch directly into a movie:
```bash
./run.sh /path/to/movie.Full-SBS.mkv
```
`run.sh` automatically compiles `native/mpv_cinema.cpp` into `godot_app/addons/mpv_cinema/bin/libmpv_cinema.linux.x86_64.so` on first run (or whenever the C++ source changes).

### Desktop Preview Mode
```bash
./run.sh --desktop
./run.sh --desktop /path/to/movie.mkv
```

## Controls

| Action | VR Controller | Desktop |
| --- | --- | --- |
| Point & Click UI | Trigger (press other hand's trigger/grip to switch active laser) | Left Click |
| Scroll Library / Lists | Thumbstick / Trackpad Up/Down | Mouse Wheel |
| Move Console | Grip (or Trigger on top header) + Thumbstick for depth | Middle-Drag or Left-Drag Header |
| Show / Hide Console | `B` / `Y` or `Menu` | `Tab` / `Esc` / `M` |
| Play / Pause | Trackpad Click (or `A` / `X`) | `Space` |
| Seek ±10s (UI hidden) | Thumbstick Left/Right | `Left` / `Right` |
| Volume ±5% | Console bar / Audio tab | `Up` / `Down` |
| Recenter View | Top bar `⌖ Recenter` or Hold `Grip` + `B`/`Y` | `R` |
| Look Around | Headset tracking | Right-Mouse Drag |

## Project Layout

```text
vr-cinema-3d/
├── run.sh                           # Auto-build & launch wrapper (VR + --desktop)
├── native/
│   ├── mpv_cinema.cpp               # C++17 libmpv + EGL + FFmpeg PGS GDExtension
│   └── build.sh                     # Compiles libmpv_cinema.linux.x86_64.so
├── godot_app/
│   ├── project.godot                # Godot 4.8 OpenXR Forward Mobile project
│   ├── openxr_action_map.tres       # WMR / HP Reverb / Oculus / Index / Vive / Pico bindings
│   ├── addons/mpv_cinema/           # GDExtension manifest & compiled binary output
│   ├── scenes/main.tscn             # Entry scene
│   ├── shaders/                     # Multiview 3D screen, bounce lighting, projector beam
│   └── scripts/                     # main, vr_rig, cinema_hall, console_ui, vr_keyboard,
│                                    # media_metadata, online_metadata, jellyfin_client, youtube_client
└── samples/
    └── test_h265_full_sbs.mkv       # Tiny HEVC Full-SBS verification clip
```

## Verification

Headless `libmpv` HEVC Full-SBS playback check:
```bash
./native/build.sh
godot --headless --xr-mode off --path godot_app --script res://scripts/verify_player.gd
```

## License

MIT — see [LICENSE](LICENSE).
