# LightMenu Multi-Device & Energy Design Spec

Derived from Stitch project `10056982878472741941` (`https://stitch.google.com/projects/10056982878472741941`).
Saved HTML references live alongside this file:
- `HomeOverview.html`
- `SmartPlugDetail.html`
- `AllPlugsElectricity.html`

## 1. Reused & Extended Tokens
All base tokens match `../DESIGN.md`:
- `surface`: `#131315` (popover background, `360px` wide, `20px` padding, `320px` content width)
- `preview-bg`: `#0B0B0D` (electricity summary well, chart card, telemetry tiles, combined KPI strip)
- `preview-border`: `rgba(255,255,255,0.08)` (`1px` border on `#0B0B0D` cards)
- `control`: `#202024` (device rows, countdown row, segmented track, refresh pill, back pill)
- `control-selected`: `#3A3A40` (active segment pill)
- `track`: `#232327` (empty proportion bar track)
- `hairline`: `rgba(255,255,255,0.08)` (vertical KPI dividers, chart dashed peak line)
- `text-primary`: `#F5F5F7`
- `text-secondary`: `#A1A1A8`
- `switch-on`: `#0A84FF` (power toggle ON & secondary plug proportion bar)
- `status-ok`: `#30D158` (connected dot, highlighted energy bar, primary plug proportion bar)
- `bar-dim`: `#30D158` at `0.38–0.45` alpha (unselected hourly/daily bars)
- `status-warn`: `#FFB020` (searching LAN / offline / connecting dot)

## 2. Screen 1: Home Overview (`HomeOverview.html`)
- **Header (`44px`):** Left `"LightMenu"` (`15px` semibold) over status dot + subtitle (`"3 devices · 2 active"` or `"Away from home LAN"`). Right: circular `32×32px` refresh/rescan button (`#202024` fill, `1px rgba(255,255,255,0.08)` border, `arrow.clockwise`).
- **Electricity Summary Card (`#0B0B0D`, radius `18`, border `1px hairline`, clickable):**
  - Top row: live total draw `"77.7 W"` (`22px` semibold tabular) left; `"All plugs ›"` (`12px` medium secondary) right.
  - Subtitle: `"1.42 kWh today"` (`12px` secondary tabular).
  - Bottom: compact 24-bar mini hourly sparkline (`~32px` tall, rounded-top bars, `#30D158` dim with latest/peak highlighted bright `#30D158`).
- **Lights Section (`"Lights"` `12px` medium secondary):**
  - Row per light (`#202024`, radius `14`, height `60px`, gap `8px`): `30×30px` circular swatch well with glowing colour/white dot matching light state, name (`14px` semibold), subtitle (`"White · 90% · 6350K"` / `"Color · 72%"` / `"Off"` / `"Searching LAN…"`), chevron `›`, and `NSSwitch` on right (toggles without navigating).
- **Smart Plugs Section (`"Smart Plugs"` `12px` medium secondary):**
  - Row per plug (`#202024`, radius `14`, height `60px`, gap `8px`): `30×30px` rounded icon well (`powerplug.fill`), name (`14px` semibold), status dot + subtitle (`"77.7 W · 235.0 V"` when on, `"Standby · 0.0 W"`, `"Off"`, or `"Searching LAN…"`), chevron `›`, and `NSSwitch` on right.

## 3. Screen 2: Smart Plug Detail (`SmartPlugDetail.html`)
- **Top Back Pill:** `"‹ Home"` capsule pill (`#202024`, height `26px`, radius `13`, `12px` medium secondary).
- **Header (`44px`):** Left device name (`15px` semibold) over status dot + `"Connected · 235.0 V"` (or `"Searching LAN…"`). Right: `NSSwitch`.
- **Live Telemetry Grid (2×2 inside `#0B0B0D` tiles, radius `14`, border `1px hairline`, height `60px` each, `8px` gap):**
  - Top-left: `Power` / `"77.7 W"` + small `#30D158` dot when drawing power
  - Top-right: `Today` / `"0.84 kWh"`
  - Bottom-left: `Voltage` / `"235.0 V"`
  - Bottom-right: `Current` / `"515 mA"` (or `"1.24 A"` when ≥ 1000 mA)
- **Consumption Section:**
  - Header row: left `"Consumption"` (`12px` medium secondary) over selected readout (`"14:00–15:00 · 78 Wh"` `12px` semibold primary tabular); right compact `CapsuleSegmentedControl` (`["24h", "7d"]`, width `84px`, height `30px`).
  - Chart card (`#0B0B0D`, radius `18`, border `1px hairline`, height `168px`): subtle top dashed peak guideline + `"Peak 84 Wh"` right label, 24 vertical rounded-top bars (or 7 wider bars in `7d`), hovered/selected bar bright `#30D158` (others dimmed `#30D158` ~0.42 alpha), x-axis labels `00`, `06`, `12`, `18`, `Now` (or short weekdays in `7d`).
- **Countdown Row (`44px`, `#202024`, radius `14`):** clock icon + `"Countdown"` left; value (`"Off"` or `"28m left"`) + up/down chevron right. Opens `NSMenu` (`Off`, `15 min`, `30 min`, `1 hour`, `2 hours`, `4 hours`).

## 4. Screen 3: All Plugs Electricity (`AllPlugsElectricity.html`)
- **Top Back Pill:** `"‹ Home"` capsule pill.
- **Header (`44px`):** Title `"Electricity"` (`15px` semibold) over status dot + `"2 smart plugs"` (`12px` secondary).
- **Combined KPI Strip (`#0B0B0D`, radius `14`, border `1px hairline`, height `64px`):** 3 equal columns separated by `1px hairline` dividers:
  - `Live draw` / `"77.7 W"`
  - `Today` / `"1.42 kWh"`
  - `Peak` / `"19:00"` (or `"--"` if no energy yet)
- **Combined Usage Chart Section:** Same header row (`"Combined Usage"` + selected readout + `"24h" | "7d"` toggle) and chart card as Screen 2.
- **By Plug Section (`"By Plug"` `12px` medium secondary):**
  - Card per plug (`#202024`, radius `14`, height `68px`, clickable to drill into Plug Detail): top row name + status dot on left, live `"77.7 W"` tabular on right; middle `6px` rounded horizontal proportion bar (`#232327` track, `#30D158` fill for first/active plug, `#0A84FF` for others); bottom subtitle `"0.84 kWh · 59%"`.
