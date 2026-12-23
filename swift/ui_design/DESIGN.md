# Menu bar light control: design spec

Status: design complete for the main popover (Color and White modes) and the menu bar icon. Visual reference: `designs.html` (same folder). Everything below is measured from that file, so treat the two as one source of truth.

## 1. What the app is

A macOS menu bar app that controls one smart light. Clicking the menu bar icon opens a popover with:

1. Light name, connection status, power switch
2. Mode toggle: Color or White
3. A color wheel (Color) or a temperature slider (White)
4. A brightness slider
5. Four scene shortcuts

Look and feel: minimal, solid near-black, large radii, Control Center style sliders. The target is the newest macOS design language. Assumption: the design was drawn against the macOS 26 language (large rounded panels, capsule controls), because that is the latest the designer could confirm. Where SwiftUI provides a native control (switch, popover chrome), prefer the native one and let the OS style it. Draw custom only what has no native equivalent: wheel, brightness slider, temperature slider, scene swatches.

Explicitly out of scope: screen sync (removed), multiple lights, Windows.

## 2. Design tokens

### Color

| Token | Value | Use |
|---|---|---|
| surface | `#131315` | Popover background |
| surface-border | `rgba(255,255,255,0.10)` | 1px popover edge |
| control | `#202024` | Segmented track |
| control-selected | `#3A3A40` | Selected segment |
| track | `#232327` | Brightness slider track |
| hairline | `rgba(255,255,255,0.08)` | Divider |
| text-primary | `#F5F5F7` | Primary text |
| text-secondary | `#A1A1A8` | Labels, unselected, end labels (7:1 on surface) |
| switch-on | `#0A84FF` | Power switch track |
| status-ok | `#30D158` | Connected dot |
| on-fill | `#1A1A1C` | Icon drawn on top of a bright slider fill |
| thumb-dark | `#0F0F11` | Temperature thumb |
| menubar-bg | `#1B1B1E` | Mockup only; the real menu bar is system drawn |

Popover shadow: `0 24px 60px rgba(0,0,0,0.55), 0 2px 8px rgba(0,0,0,0.4)`.

### Type

System font (SF Pro). The mockup falls back to Inter off a Mac, so do not copy Inter into the app.

| Role | Size / weight |
|---|---|
| Light name | 15 / 600, letter-spacing -0.01em |
| Segment label (selected) | 13 / 600 |
| Segment label (unselected) | 13 / 500 |
| Section label | 12 / 500, text-secondary |
| Value readout (brightness %) | 12 / 500, text-primary, tabular digits |
| Status, scene label, end labels | 12 / 400, text-secondary |
| Selected scene label | 12 / 500, text-primary |
| Temperature value | 16 / 600, tabular digits; the "K" is 12 / 500 text-secondary |

### Shape and spacing

- Popover: 360 wide, padding 20, corner radius 26, vertical gap between sections 20.
- Segmented control and slider tracks are fully rounded (capsule).
- Minimum hit target: 44 high.

## 3. Layout (top to bottom)

All widths are inside the 20px padding, so content width is 320.

### 3.1 Header (44 high)
- Left: light name (15/600) over a status line (6px dot `status-ok` + "Connected", 12/400), 3px apart.
- Right: power switch. Hit area 52 x 44. Visual: track 46 x 28, radius 14, `switch-on` when on; white thumb 24 x 24 inset 2px with shadow `0 2px 4px rgba(0,0,0,0.35)`.

### 3.2 Mode toggle (40 high)
- Two equal segments: Color, White. Track `control`, padding 3, gap 2, capsule.
- Selected segment: `control-selected`, label 13/600 primary. Unselected: 13/500 secondary, hover primary.

### 3.3 Color wheel (Color mode, 240 x 240, centered)
- Hue runs clockwise starting at the top: angle 0 = red, 60 = yellow, 120 = green, 180 = cyan, 240 = blue, 300 = magenta.
- Saturation runs from the center (0, white) to the edge (1, full color). Draw it as a radial white-to-transparent gradient over a conic hue gradient.
- 1px inset ring `rgba(255,255,255,0.12)`.
- Puck: 28 x 28 circle, 3px white border, filled with the currently selected color, shadow `0 2px 8px rgba(0,0,0,0.5)` plus a 1px `rgba(0,0,0,0.2)` outline.
- Pointer mapping: from the wheel center, `hue = atan2(dx, -dy)` in degrees normalized to 0 to 360; `saturation = min(1, distance / radius)`. Value is always 1 here; brightness is the separate slider.
- Reference sample in the mockup: hue 28, saturation 0.78, color `#FF9538`.

### 3.4 Temperature slider (White mode)
- Label "Temperature" (12/500 secondary), then a track 64 high, capsule.
- Track gradient, left to right (warm to cool): `#FF8E1C 0%`, `#FFB36B 22%`, `#FFD6AE 44%`, `#FFEFE0 66%`, `#F4F6FF 82%`, `#CFE0FF 100%`.
- Thumb: 76 x 56, capsule, `thumb-dark`, 1px `rgba(255,255,255,0.16)` border, shadow `0 4px 14px rgba(0,0,0,0.45)`. The current value sits inside it, for example `3400K`.
- Thumb position: `left = 4 + t * (320 - 76 - 8)` where `t = (K - Kmin) / (Kmax - Kmin)`. The thumb never leaves the track; the 4px inset applies both sides.
- Below the track: end labels "2000K" and "6500K", 12/400 secondary, inset 8px each side.
- Mockup sample: 3400K, which gives about `#FFC384` for the fill color elsewhere.
- Assumption: 2000K to 6500K is a design placeholder. The real range is device specific. Read it from the device, clamp, and render the real min and max in the end labels.

### 3.5 Brightness slider
- Label row: "Brightness" left (12/500 secondary), percentage right (12/500 primary, tabular).
- Track 44 high, capsule, `track`, clips its content.
- Fill: from the left edge to the value. Fill color is the light's current display color: the wheel color in Color mode, the kelvin color in White mode. Mockup sample: 72%.
- Handle: a 4 x 18 pill, `rgba(0,0,0,0.4)`, vertically centered, its left edge 12px inside the fill's right edge.
- Sun icon: 20px, 2px stroke, `on-fill`, 14px from the left, vertically centered.
- Known gap: below roughly 12% the sun icon sits over the empty track where `on-fill` has almost no contrast. Switch the icon to `text-secondary` when the fill is narrower than the icon's right edge (about 34px).

### 3.6 Divider
1px `hairline`, full width.

### 3.7 Scenes
- Label "Scenes" (12/500 secondary), 12px gap, then a four-column grid with 8px gaps.
- Each scene is a button: 44px circular swatch, 10px gap, label (12/400 secondary). Hit area is the full 44 x 68 cell.
- Swatch has a 1px inset ring `rgba(255,255,255,0.14)`.
- Selected scene: extra rings `0 0 0 3px surface, 0 0 0 5px text-primary`, label becomes 12/500 primary.

Color-mode scenes:

| Scene | Swatch |
|---|---|
| Romantic | `#FF4D7E` |
| Party | conic gradient `#FF3B8D, #FFB020, #34D399, #38BDF8, #A855F7, #FF3B8D` |
| Gaming | `#9B5CFF` |
| Developer | `#2ED47A` |

White-mode scenes (not yet revised):

| Scene | Swatch |
|---|---|
| Reading | `#FFC384` (selected in the White mockup, matches 3400K) |
| Focus | `#DCE8FF` |
| Relax | `#FF9538` |
| Night | `#6E56F2` |

In the Color mockup no scene is selected, because the shown orange matches none of them.

## 4. Menu bar icon

- Glyph: a light bulb, 18px in the menu bar, 2px stroke, rounded caps and joins (Lucide `lightbulb` geometry, ISC license). Path data: `M15 14c.2-1 .7-1.7 1.5-2.5 1-.9 1.5-2.2 1.5-3.5A6 6 0 0 0 6 8c0 1 .2 2.2 1.5 3.5.7.7 1.3 1.5 1.5 2.5`, `M9 18h6`, `M10 22h4` on a 24 x 24 grid.
- Off: outline only, stroke `#8E8E96`, no dot.
- On, Color: bulb body filled `#F5F5F7`, plus a small dot (about 7 to 9px, 1.5 to 2px ring in the menu bar color) at the bottom right showing the light's current color.
- On, White: same, dot shows the current white.
- Popover open: a rounded highlight behind the icon, 30 x 24, radius 7, `rgba(255,255,255,0.18)`.
- Real implementation note: the system tints template images. A colored dot requires a non-template image, so the agent must decide between a non-template icon (colored dot, but it will not adapt to the menu bar tint) and a template icon with a monochrome on/off change only. Decide this early; see HANDOFF.md.

## 5. States and behavior

| Interaction | Result |
|---|---|
| Power switch | Toggles the light. See "Off state" below. |
| Mode toggle | Swaps wheel for temperature slider (and back). The light switches to that mode. Brightness is kept. |
| Wheel drag or click | Updates hue and saturation continuously. |
| Temperature drag | Updates Kelvin continuously; thumb value updates live. |
| Brightness drag | Updates brightness continuously. Never below 1%. |
| Scene tap | Applies the scene's mode, color or Kelvin, and brightness. Marks that scene selected. |
| Any manual change | Clears the selected scene unless the values still equal the scene's. |
| Popover height | Changes between modes (Color is taller). Animate the height; keep the top edge fixed under the menu bar. |

Off state: not drawn. Proposed: controls dim to about 40% opacity and stay interactive; touching any of them turns the light on. Treat as a proposal and confirm.

## 6. Accessibility

- Every control is a real control: switch, two-option picker, sliders for the three drag controls, buttons for scenes.
- Wheel needs a keyboard route: two sliders (hue, saturation) exposed to assistive tech, or arrow keys that move the puck.
- Icon-only controls need labels: power switch ("Power"), menu bar icon ("Light, on, color").
- Text contrast is at least 4.5:1 against its background. Colors that must be told apart also differ in lightness.
- Respect Reduce Motion for the popover height animation.

## 7. Not designed yet

- Disconnected or error state, and what "Connecting" looks like.
- First run: entering device ID, local key, IP address.
- Settings window (launch at login, scene editing, device list).
- The popover when the light is off.
- Editing, renaming or adding scenes. Party is multicolor, which implies animation or a color cycle that is not specified.
- Whether scenes are shared across Color and White modes. The White tab currently shows colored scenes (Relax, Night), which contradicts a white-only mode.
- Light and Dark appearance: only dark is designed.
