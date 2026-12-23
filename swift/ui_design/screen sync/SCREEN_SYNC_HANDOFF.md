# Handoff: add screen sync to the existing menu bar light app

Audience: an AI coding agent working in the user's existing codebase. Read this, then `SCREEN_SYNC_DESIGN.md`, then open `screen-sync.html`. The Color, White, scenes, power and brightness features are already implemented. Do not rebuild or restyle them. Reuse their components and tokens.

## Goal

Add a third mode, Screen, to the existing mode toggle. In Screen mode the app captures the chosen display, reduces it to one color several times per second, smooths it, and sets the bulb to that color. It keeps running after the popover closes.

## Reference implementation (do not depend on it)

https://github.com/amanlall/tuya-screen-sync is the user's backend reference. Python, Windows first. Read these modules for the algorithms and port the logic to Swift:

- `wipro_lights/extract.py`: the three extraction algorithms (dominant, average, boosted)
- `wipro_lights/sync.py`: capture, extract, smooth, threshold, send loop
- `wipro_lights/colour.py`: color conversions and the perceptual distance used for the threshold
- `wipro_lights/capture.py`: Windows capture. Do not port. Use the macOS approach below.

From the README: one color per frame; modes `average`, `boosted`, `dominant` (default); `--fps` default 5; `--alpha` default 0.35 (smoothing, 1.0 disables it); `--threshold` default 2.0 (skip sends when the color barely changed); `--stride` default 8; `--monitor` selects a display. I have only read the README, not the source files, so confirm the exact math in `extract.py` and `sync.py` before porting.

## What to build

### 1. Mode and state
Extend the existing mode type with a Screen case and add sync settings:

```swift
enum LightMode { case color, white, screen }   // add .screen

struct ScreenSyncSettings {
    var displayID: CGDirectDisplayID?   // nil = main display
    var extraction: Extraction          // .dominant (default), .average, .boosted
    var fps: Double = 5
    var alpha: Double = 0.35
    var threshold: Double = 2.0
}
```

Keep existing state fields. Entering Screen mode does not erase the Color or White values; leaving it restores the last ones.

### 2. Capture (macOS)
- Use ScreenCaptureKit (`SCStream`) with an `SCContentFilter` for the chosen display.
- Exclude this app's own windows from the filter, otherwise the popover pollutes the sampled color.
- Ask for a small output size and a pixel format you can read cheaply (BGRA). Set `minimumFrameInterval` from the fps. Do not capture at full resolution; this replaces the repo's stride idea.
- Needs the Screen Recording permission. Handle first run, denied, and granted-but-needs-restart states.
- If the thumbnail in the preview box is live, reuse the same frames at a lower rate instead of a second capture.

### 3. Extraction, smoothing, send
Pipeline per frame: capture, extract (per mode), smooth, threshold, send.
- Smoothing is an exponential moving average controlled by alpha. Confirm the exact form in `sync.py`.
- Skip a send when the perceptual distance to the last sent color is under the threshold.
- Send at most `fps` times per second. The reference README warns bulbs slow down or drop the connection when flooded. Never exceed about 10 per second.
- Send through the existing light controller used by Color and White. Do not add a second device path.
- Brightness is manual. The brightness slider keeps working. Following screen brightness is out of scope here.

### 4. UI
Match `screen-sync.html` and the measurements in `SCREEN_SYNC_DESIGN.md`:
- Third segment "Screen" in the mode toggle, in every mode's popover.
- Preview box: mini screen thumbnail, arrow, result circle with glow and hex.
- Display row and Mode row opening menus. Mode menu items carry a one line description.
- Header status "Following screen" while syncing.
- Brightness fill takes the sent color.
- No scenes, no divider, shorter popover. Animate the height.
- Menu bar icon: new badge state while syncing, as specified.

### 5. Lifecycle
- Sync runs after the popover closes.
- Stop on mode change away from Screen, on power off, and on quit.
- Pause on screen lock, display sleep and system sleep. Resume on wake.
- If the chosen display disappears, fall back to the main display and tell the user.

## Milestones

1. **Pipeline without UI.** Capture, extract, smooth, threshold. Log the color and the send rate. Compare Dominant, Average and Boosted on a few screens.
2. **Wire to the light.** Send through the existing controller. Confirm the send rate stays at or below the limit and the bulb stays connected for 10 minutes.
3. **UI.** Tab, preview, rows, status, brightness tint, menu bar badge.
4. **Edge cases.** Permissions, sleep and wake, display changes, errors.

Stop and show the user after milestone 2 with a short screen recording or description of how the bulb behaves.

## Acceptance criteria

- Selecting Screen starts following the chosen display and the bulb color visibly tracks the screen.
- Switching away from Screen stops capture within one second and restores that mode's previous values.
- Display and Mode menus change behavior immediately.
- No more than 10 commands per second, and 5 per second by default.
- A static screen results in no repeated sends once the threshold applies.
- The popover itself never shifts the sampled color.
- Sync keeps running with the popover closed, and the menu bar badge shows it.
- Lock, sleep and wake do not crash or leave capture running.
- Screen Recording denied shows a clear state, not a silent failure.
- Visuals match `screen-sync.html`.

## Risks and questions for the user

- Screen Recording permission prompt and its wording. The user must be told why it is needed.
- Protected (DRM) video captures black. Decide what the bulb does when the screen is black: hold the last color, or go dark.
- Should the mini screen be live or static? Live costs extra capture.
- Where do fps, smoothing, threshold and "follow screen brightness" live? The design assumes a Settings window that does not exist yet.
- Does the bulb tolerate 5 updates per second without lag? Test on the real device.

## Do not

- Change Color, White or scenes behavior or styling.
- Add zones, edge sampling or per-region colors.
- Capture at full resolution, or capture twice for preview and sync.
- Copy Windows specific code from the reference repo.
