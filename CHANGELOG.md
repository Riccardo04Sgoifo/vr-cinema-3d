# Changelog

All notable changes to **VR Cinema 3D** are documented in this file.

## [1.0.0] - 2026-12-28

### Highlights
- **Native Linux OpenXR + `libmpv` 3D Cinema** built on Godot 4.8 (Forward Mobile) and a self-contained C++17 `libmpv` + FFmpeg GDExtension.
- **Full-Resolution Stereoscopic 3D Playback**: Hardware-decoded H.265/HEVC (8/10-bit HDR with spline tone-mapping), AV1, and H.264 in **Full-SBS**, **Half-SBS**, **Full-OU**, **Half-OU**, and **2D** via OpenXR multiview `VIEW_INDEX` shader with automatic format/aspect detection and eye-swap.
- **4 Real-World Procedural Auditoriums**: Grand Cinema (23° rake), Giant Screen (28° rake), Classic Multiplex (19° + balcony), and Private VIP (13°) with 2-pass GPU area-averaged 16×9 screen-bounce radiosity (true pitch-black dark scenes + subtle mid/rear side lights), per-theater screen-size bounds matching the unobstructed room opening, curved-row seats oriented normal to their arc, rough fabric/carpet/acoustic wall textures, sliding velvet masking curtains, and an analytical Gaussian volumetric rear projector beam.
- **Playback-Only Sleep Prevention**: Automatically inhibits Linux desktop/Wayland idle (`DisplayServer.screen_set_keep_on`, `systemd-inhibit`, DBus `ScreenSaver`) and SteamVR HMD standby (`IVRSettings_003` crash-safe watchdog) only while media is actively playing, restoring normal sleep on pause, stop, or exit.
- **Stereoscopic 3D Subtitles**: Supports both text (`SRT`/`ASS`/`VTT`) and Blu-ray bitmap (`PGS` via threaded FFmpeg decode) subtitles floating cleanly in 3D space with adjustable Depth, Height, Scale, and 1-click `CC ON/OFF`.
- **Curved Translucent 3D VR Console + Pop-Up VR Keyboard**: Single-active-hand laser with always-on-top cursor, grab-and-drag console positioning, mid-string caret editing (`◀`/`▶`), smooth analog joystick scrolling, and native OpenXR profiles for WMR (`holographic_controller`), HP Reverb G2, Oculus/Meta Touch, Valve Index, HTC Vive, and Pico 4.
- **Local Library, Jellyfin (10.9–12.x), and YouTube**:
  - Threaded non-freezing folder scan + incremental UI loading, List & 4-column Poster Grid views, smart `Subfolders` grouping, pinned Quick Places, strict TV series + relaxed movie IMDb/Wikipedia metadata with verified-first sorting and season/episode tags.
  - Jellyfin LAN + Tailscale auto-discovery (UDP `7359` + TCP `8096`/`8920`), password-free **Quick Connect**, encrypted Linux OS keyring session storage (`secret-tool` via stdin pipe), and HTTP header streaming authentication (zero tokens in URLs or plaintext config files).
  - YouTube search and URL playback via `yt-dlp`.
- **Audio Engine Controls**: PipeWire / PulseAudio / ALSA output device picker, 0–150% volume, Dialogue Boost (night mode), channel downmix (`Auto`, `Stereo`, `5.1`, `7.1`), audio sync delay, and audio track selection.
- **Packaging & CI**: One-command Linux installer (`install.sh` / `uninstall.sh`), XDG `.desktop` entry + SVG icon, release tarball builder (`scripts/package_release.sh`), and GitHub Actions CI.
