# SmartWatts

A native macOS menu-bar app for **Tuya-compatible smart lights and smart plugs** (such as Wipro Next bulbs and ANTELA energy-monitoring plugs): multi-device home overview, colour wheel, white temperature, brightness, scenes, live plug telemetry, hourly & daily electricity charts, and **Screen Sync** mode.

<p align="center">
  <img src="assets/app-icon.png" alt="SmartWatts App Icon" width="160" />
</p>

Built as a pure-AppKit popover with the **Tuya LAN protocol (v3.5)** and pure-Swift UDP LAN discovery underneath. Devices respond in **20-50 ms**, locally, with no cloud round-trip and no quota.

Also included: the native Swift `swctl` CLI over the same LAN protocol (`swctl devices | discover | status | on | off | colour red | plug <name> | energy`), handy for scripts and shortcuts.

<table>
  <tr>
    <th>Home overview</th>
    <th>Light: Music scene</th>
    <th>Smart plug</th>
    <th>All plugs</th>
  </tr>
  <tr valign="top">
    <td><img src="assets/screenshots/home.png" alt="SmartWatts Home overview" width="200" /></td>
    <td><img src="assets/screenshots/light-music.png" alt="SmartWatts Light: Music scene" width="200" /></td>
    <td><img src="assets/screenshots/plug.png" alt="SmartWatts Smart plug" width="200" /></td>
    <td><img src="assets/screenshots/electricity.png" alt="SmartWatts All plugs" width="200" /></td>
  </tr>
</table>

> Originally evolved from [`tabspacecoder/lightctl`](https://github.com/tabspacecoder/lightctl) (archived).

---

## Requirements

| | |
|---|---|
| Mac | macOS 14 (Sonoma) or newer, Apple Silicon or Intel |
| Devices | Any Tuya-compatible colour bulb and/or energy-monitoring smart plug (`cz` category) |
| Network | Devices on **2.4 GHz** Wi-Fi, Mac on the same local network/subnet |
| One-time key setup | ~2 min via **Smart Life** or **Tuya Smart** QR login (no `iot.tuya.com` trial needed; Python used once at setup) |

The app itself has no runtime dependency on Python; fetching your device keys is the only step that uses it.

---

## Setup

### 1. Pair your devices (skip if already in Smart Life / Tuya Smart)

Pair your lights and smart plugs into **Smart Life** or **Tuya Smart** over **2.4 GHz** Wi-Fi.

> The Wipro app's own account-link QR is known to be broken, so pair with **Smart Life** or **Tuya Smart** if needed.

### 2. Pull your device IDs & local keys via QR login (once, ~2 min)

Tuya devices encrypt LAN traffic with a per-device **local key**. The easiest way to read keys for all your **Smart Life** or **Tuya Smart** devices (bulbs and plugs) without an `iot.tuya.com` developer project or active IoT Core trial is via **QR login** (`tuya-device-sharing-sdk`, the same flow Home Assistant uses):

1. In the **Smart Life** or **Tuya Smart** app, copy your **User Code**:
   **Me → Settings (gear icon) → Account and Security → User Code**.
2. Install dependencies once and run the QR key fetcher from the repo root:

```bash
python3 -m venv .venv
.venv/bin/python -m pip install tuya-device-sharing-sdk cryptography qrcode pillow
.venv/bin/python pull_keys_qr.py --user-code <YOUR_USER_CODE> --scan
```

3. A QR code is printed in the terminal and opened as `/tmp/tuya-qr.png`. Scan it with the **Smart Life** or **Tuya Smart** app (**Me → top-right scanner icon**) and confirm.

The script writes `devices.json` (gitignored, mode `600`) with each device's **`id`**, **`key`**, local IP, and datapoint map, and caches your sharing session in `.tuya-sharing-session.json` (gitignored, mode `600`) so future refreshes don't need a new scan (pass `--reauth` to force one).

> **Away from home Wi-Fi?** Omit `--scan` to fetch keys over the internet first, then run `swctl discover` (or let `SmartWatts` auto-discover) once you're back on your home network.
>
> **Alternative (`iot.tuya.com`):** You can also link Smart Life / Tuya Smart to a free `iot.tuya.com` Cloud Project and run `tinytuya wizard`. Both methods are covered in [`tuya-keys-ref.md`](tuya-keys-ref.md).

### 3. Device config & automatic LAN IP discovery

`SmartWatts` and the `swctl` CLI load multiple lights and smart plugs from `devices.json` automatically in this order:

1. `$LIGHTCTL_DEVICES`
2. `~/.config/lightctl/devices.json`
3. `~/Documents/Projects/lightctl/devices.json`

Discovered LAN IPv4 addresses are cached in `~/.config/lightctl/lan-ips.json` (mode `600`, override with `$LIGHTCTL_LAN_IPS`) via pure-Swift UDP discovery (`6666`/`6667`/`7000`), so DHCP changes are handled without editing config files.

### 4. Build & launch

```bash
./swift/scripts/build-app.sh
open swift/build/SmartWatts.app
```

First launch asks for **Local Network** permission. Allow it in **System Settings → Privacy & Security → Local Network**. Devices respond locally in well under 100 ms.

---

## Using the app

- **Home Overview:** see all configured lights and smart plugs at a glance, live total wattage, toggle power independently, and drill into any device or combined electricity view.
- **Light Detail:** **Color tab** (hue/saturation wheel + brightness + scenes: Romantic, Party, Disco, Music, Gaming, Developer), **White tab** (2000-6500 K + scenes: Reading, Focus, Relax, Night), and **Screen Sync** (follows the dominant display color, continues syncing with popover closed).
- **Disco & Music scenes:** Disco jumps between vivid colours twice a second. Music changes colour on the beat of whatever the Mac is playing, and holds its colour when nothing is. The first use asks for **System Audio Recording** permission (macOS 14.2+); audio is analysed in memory and never stored or sent. Changes stay under 3 a second for photosensitivity.
- **Smart Plug Detail:** power toggle, countdown timer, live telemetry (`W`, `V`, `mA`), and interactive **24-hour / 7-day** energy bar chart.
- **All Plugs Electricity:** combined live draw, Today `kWh`, peak hour, 24-hour / 7-day chart, and per-plug breakdown bars. Hourly readings are integrated locally into `~/.config/lightctl/energy.json` (override with `$LIGHTCTL_ENERGY_PATH`) while the Mac is awake on your home network.
- **Right-click the menu bar icon:** quick power toggles for all lights and plugs (with live Watts), Rescan Local Network, Open SmartWatts, Quit SmartWatts.

### Menu Bar Icon States

The **house-plug + lightning bolt** glyph adapts to your home state:
- **Off / Idle:** Grey `#8E8E96` outline.
- **Light On:** Filled white with active light color dot.
- **Plug Active:** Filled white with emerald `#30D158` dot.
- **Screen Sync:** Filled white with blue-to-amber screen badge.

---

## Swift CLI (`smartwatts`)

```bash
swctl devices                                     # list configured lights & plugs
swctl discover                                    # UDP LAN scan & cache device IPs
swctl status [-d <name|id>]                       # light state
swctl on | off | toggle [-d <name|id>]
swctl white 3000K 70 [-d <name|id>]
swctl colour red [-d <name|id>]
swctl disco 60 [-d <name|id>]                      # colour jumps for 60 s, then restore the light
swctl plug <name|id> [status | on | off | toggle | countdown <min|off>]
swctl energy [name|all] [--7d]                    # Today kWh + 24h (or 7d) terminal chart
```

---

## Building & Testing

```bash
cd swift
swift build -c release
swift test
```

### Repository layout

```text
smartwatts/
├── assets/                    # SmartWatts app icon (PNG + ICNS)
├── swift/
│   ├── Package.swift          # SwiftPM package (TuyaKit, SmartWatts, swctl)
│   ├── scripts/build-app.sh   # Builds SmartWatts.app + smartwatts CLI
│   ├── Sources/TuyaKit/       # Tuya LAN v3.5, UDP discovery, Plug DPs, EnergyStore
│   ├── Sources/SmartWatts/    # AppKit popover UI, charts, Screen Sync, App Intents
│   ├── Sources/SmartWattsCLI/ # Native Swift CLI
│   ├── Tests/TuyaKitTests/    # Unit tests
│   └── ui_design/             # Design tokens & Stitch HTML references
├── pull_keys_qr.py            # Smart Life / Tuya Smart QR login key fetcher
├── tuya-keys-ref.md           # Detailed local-key walkthrough
└── LICENSE                    # MIT
```

---

## Security

`devices.json`, `bulb.json`, `.tuya-sharing-session.json`, `lan-ips.json`, and `.env` contain sensitive per-device keys/tokens. They are gitignored and should never be committed or shared.

## License

MIT. See [LICENSE](LICENSE).
