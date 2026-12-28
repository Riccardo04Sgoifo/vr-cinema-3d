# Contributing to VR Cinema 3D

Contributions, bug reports, OpenXR controller bindings, and distro packaging improvements are very welcome!

## Development Setup

1. Install dependencies (see [README.md](README.md#requirements)).
2. Build the native `libmpv` GDExtension:
   ```bash
   ./native/build.sh
   ```
3. Run in desktop preview mode (no headset needed for UI/shader work):
   ```bash
   ./run.sh --desktop
   ```
4. Run the headless verification test before opening a PR:
   ```bash
   godot --headless --xr-mode off --path godot_app --script res://scripts/verify_player.gd
   ```

## Guidelines
- Keep personal paths, LAN IPs, and credentials completely out of source files and commits.
- If you add a new GDScript `class_name`, run `godot --headless --xr-mode off --import --path godot_app` locally to verify class registration.
- Never store passwords or session tokens in plaintext files or pass secrets as CLI arguments.
