# Screen sync: design spec

Scope: only the Screen mode of the menu bar light control. Color, White, scenes, power, brightness and the menu bar icon base are already implemented, so this file reuses their tokens and components and only specifies what is new. Visual reference: `screen-sync.html` (same folder).

## 1. What it does

In Screen mode the light follows the screen. The app looks at the display, reduces what it sees to one color, and sets the bulb to that color several times per second. The bulb keeps following after the popover closes, until the user leaves Screen mode, turns the light off, or quits.

The backend model comes from https://github.com/amanlall/tuya-screen-sync: one color per frame (not per zone), three extraction modes, a frame rate, smoothing, and a minimum change threshold. The design shows exactly that, so there are no edge zones or per-region colors anywhere in the UI.

## 2. Reused tokens

Same as the existing app. Listed so nothing is invented:

| Token | Value |
|---|---|
| surface | `#131315` |
| control (row background) | `#202024` |
| control-selected (active segment) | `#3A3A40` |
| track (brightness) | `#232327` |
| text-primary | `#F5F5F7` |
| text-secondary | `#A1A1A8` |
| status-ok | `#30D158` |
| on-fill | `#1A1A1C` |

New tokens, used only by the preview:

| Token | Value | Use |
|---|---|---|
| preview-bg | `#0B0B0D` | Preview box |
| preview-border | `rgba(255,255,255,0.08)` | 1px box edge |
| screen-ring | `#26262B` | 3px ring around the mini screen |

## 3. Layout (top to bottom, inside the standard 20px popover padding, 320 content width, 20px between sections)

1. **Header.** Same as other modes. The status line reads "Following screen" while syncing (green dot as usual).
2. **Mode toggle.** Three segments: Color, White, Screen. Screen is selected (`control-selected`, 13/600 primary).
3. **Sync block** (three items, 10px apart):
   1. Preview box
   2. Display row
   3. Mode row
4. **Brightness slider.** Unchanged component. Its fill color is the color currently sent to the bulb.

No divider and no scenes in this mode. The popover is therefore shorter than Color mode. Animate the height change like the other mode switches.

### 3.1 Preview box
- 128 high, full width, padding 16 vertical and 20 horizontal, `preview-bg`, 1px `preview-border`, radius 18.
- Flex row, space between, vertically centered, three items:
  - **Mini screen**: 150 x 94, radius 8, 3px outer ring `screen-ring` (drawn as a spread shadow, not layout). Shows a low frame rate thumbnail of the selected display. The mockup uses a placeholder vertical gradient.
  - **Arrow**: 20px, 2px stroke, `text-secondary`, pointing right. Meaning: the whole screen becomes one color.
  - **Result column**: 84 wide, centered. A 52px circle filled with the color being sent, with a glow `0 0 28px rgba(<that color>, 0.55)`. 10px below it, the hex in 13/500 primary with tabular digits (mockup: `#D9894F`).
- Accessibility: the box is an image with the label "Whole screen reduced to one color, <hex>". Update the label as the color changes, but not more than about once per second so VoiceOver is not flooded.

### 3.2 Display row
- 44 high, full width, radius 14, `control` background, padding 0 14. It is a button that opens a menu.
- Left: "Display" 13/400 secondary. Right: current display name 13/500 primary, then a 14px up-down chevron (2px stroke, secondary), 6px apart.
- Menu lists all displays by system name, with the main display first. Mockup value: "Built-in Retina". Maps to the repo's `--monitor` option, default primary.
- Truncate a long name with an ellipsis; the label stays fixed.

### 3.3 Mode row
- Same dimensions and style as the Display row. Label "Mode". Value "Dominant" (default).
- Menu has three items, each with a one line secondary description taken from the repo README:

| Item | Description |
|---|---|
| Dominant | Picks the most vivid color on screen. Default. |
| Average | The mean of all pixels. Stable, but mixed content can look grey. |
| Boosted | The mean, pushed toward full saturation. |

- Mark the current item with a check. Maps to `--mode`.
- Behavior note from the repo: Dominant weights a hue histogram by saturation and brightness, so a small vivid area can beat a large grey one. It falls back to Boosted when the screen has no real color.

### 3.4 Brightness
- The existing slider. In Screen mode it sets the bulb's brightness manually while the color comes from the screen.
- Fill color follows the sent color, so the slider tints with the screen. Keep the sun icon visibility rule from the base spec (switch the icon to secondary below about 12%).
- Following the screen's own brightness is a separate repo option (`--brightness-follow`, off by default). It is not in this popover. See "Not designed yet".

## 4. Menu bar icon

- New state "Screen sync": same filled bulb as the on states, plus a small rounded rectangle badge at the bottom right in place of the color dot.
- Badge: about 13 x 9, radius 3, 2px ring in the menu bar color, filled with a diagonal gradient `#3B5CA8` to `#D9894F` in the mockup. Meaning: the badge means "following a screen". It does not need to track the live color.
- Accessibility label: "Light is on, syncing with screen".
- If the existing icon uses a template image with a colored dot, this badge follows the same rule as the dot.

## 5. Behavior

| Interaction | Result |
|---|---|
| Select Screen tab | Starts sync (after permission, see below). Header status becomes "Following screen". |
| Select Color or White | Stops sync and applies that mode's last values. |
| Power off | Stops sync and capture. Power on while in Screen mode resumes sync. |
| Display menu | Changes the captured display immediately. |
| Mode menu | Changes the extraction mode immediately. |
| Brightness drag | Sets bulb brightness. Does not stop sync. |
| Popover closes | Sync continues. The menu bar badge shows it is still running. |
| Screen locks, display sleeps, system sleeps | Pause capture. Resume on wake without user action. |

Behavior values to match the reference repo unless the user says otherwise:

| Setting | Default | Meaning |
|---|---|---|
| Frame rate | 5 per second | Sends per second. The repo says raise to at most about 10, and bulbs slow down or drop connections if flooded. |
| Smoothing alpha | 0.35 | Lower is calmer, 1.0 turns smoothing off. |
| Change threshold | 2.0 | Skip a send when the color barely changed. |
| Sample coarseness (stride) | 8 | Every Nth pixel is sampled. Higher is faster and coarser. |

## 6. Not designed yet

- Permission needed: macOS asks for Screen Recording access. No state is drawn for "not granted yet", "denied" or "needs restart".
- Settings for frame rate, smoothing, threshold and "follow screen brightness".
- Error states: bulb unreachable while syncing, display unplugged, capture failed.
- Whether the mini screen is a live thumbnail or stays a static icon (a live one costs extra, see the handoff).
- Protected video (DRM) can capture as black, which makes the light go dark or fall back. Needs a decision on what the preview and bulb show.
- Light appearance: only dark is designed.
