# Changelog

All notable changes to SmartWatts are documented in this file.

## [Unreleased]

### Added
- **Disco scene:** jumps between vivid colours twice a second. Also `swctl disco [seconds]`, which restores the light afterwards.
- **Music scene:** changes colour on the beat of whatever the Mac is playing, using a Core Audio tap (macOS 14.2+, System Audio Recording permission) and an on-device beat detector.

### Fixed
- `ToggleLightIntent` now compiles with Swift 6.1.
- Animated scenes stay highlighted while they run.

## [1.0.1] - 2026-12-23

### Fixed
- **Smart plug on/off state & live telemetry:** Poll `switch_1` (DP `1`) and `countdown_1` (DP `9`) alongside power metrics via `PlugDP.allStatusIDs = [1, 9, 17, 18, 19, 20]` with a `150 ms` gap after `query()` so Tuya v3.5 plugs report their relay state reliably.
- **Avoid showing unknown plug state as "Off":** Added `PlugState.effectiveIsOn` (trusts DP `1` when known, infers `true` when live wattage exceeds `0.5 W`, and keeps `nil` otherwise). Overview, Plug Detail, All Plugs Electricity, and the right-click menu now show `"Syncing..."` instead of `"Off"` and no longer hide live Watts or current before DP `1` arrives.
- Added regression test assertions in `TuyaKitTests` for `PlugDP.allStatusIDs` and `PlugState.effectiveIsOn`.

## [1.0.0] - 2026-12-23

### Added
- Initial **SmartWatts** release for macOS 14+ (Apple Silicon), evolved from `tabspacecoder/lightctl`.
- Multi-device **Home Overview**, **Light Detail** (Color, White, Scenes, Screen Sync), **Smart Plug Detail** (live `W`, `V`, `mA`, countdown, `24h` / `7d` bar chart), and **All Plugs Electricity** combined view.
- Pure-Swift Tuya LAN v3.5 protocol (`TuyaKit`), UDP LAN discovery (`6666`/`6667`/`7000`), and local calendar-aligned `EnergyStore` (`~/.config/lightctl/energy.json`).
- Native Swift CLI (`swctl`) with `devices`, `discover`, `plug`, and `energy` commands.
- Smart Life / Tuya Smart QR key-fetching script (`pull_keys_qr.py`) using `tuya-device-sharing-sdk`.
- Custom SmartWatts app icon (`assets/AppIcon.icns`) and 4-state house-plug menu bar glyph.
- Siri / App Shortcuts intents for lights, smart plugs, and electricity usage.
