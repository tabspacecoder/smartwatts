# Handoff: build the menu bar light control app

Audience: an AI coding agent. Read this file first, then `DESIGN.md`, then open `designs.html` in a browser. When they disagree, `designs.html` wins for visuals and `DESIGN.md` wins for behavior.

## Goal

Build a native macOS menu bar app that controls one Tuya based smart bulb on the local network. The popover has a power switch, a Color / White mode toggle, a color wheel or a temperature slider, a brightness slider, and four scene shortcuts. No screen sync.

## Inputs you have

| File | What it is |
|---|---|
| `DESIGN.md` | Tokens, measurements, component specs, behavior table, gaps |
| `designs.html` | The finished designs: Color popover, White popover, menu bar icon states |
| User's backend reference | https://github.com/amanlall/tuya-screen-sync (Python, Windows first) |

About the backend repo, from its README: it controls a Wipro B22 bulb (a rebranded Tuya device) over the local network using `tinytuya`, with local latency of 20 to 50 ms against 300 to 800 ms for the cloud. Settings come from `.env` (`BULB_DEVICE_ID`, `BULB_LOCAL_KEY`, `BULB_IP`, `BULB_VERSION=auto`). Its `bulb.py` (`BulbController`) is the only module that knows about Tuya. It also says bulbs slow down or drop the connection when flooded with updates, and suggests 5 updates per second, 10 at most. The screen capture and sync code is not relevant here: it uses Windows only capture (dxcam). Use the repo as a protocol reference, not as a dependency.

## Proposed stack (confirm with the user before committing)

- Language and UI: Swift, SwiftUI, `MenuBarExtra` with the window style, so the popover is a real SwiftUI view.
- Deployment target: latest macOS the installed Xcode supports. The user asked for the macOS 27 look; the designs were drawn against the macOS 26 language. Check which SDK is installed and use native controls where they exist.
- Structure: a `LightController` protocol that the UI talks to, with a fake in-memory implementation for development and a Tuya implementation for real use.

Open decision, Tuya transport on macOS. Pick one and tell the user why:
1. Look for a maintained Swift or Objective-C Tuya local protocol library first. If a good one exists, use it.
2. If none, prototype with a small helper process that runs `tinytuya` and talks to the app over stdin/stdout JSON. Fast to prove, but shipping a Python runtime inside a signed and notarized app is awkward.
3. Implement the Tuya local protocol natively in Swift. Most work, cleanest result.

Do not start with option 3 without telling the user.

## State model

```swift
enum LightMode { case color, white }

struct LightState {
    var isOn: Bool
    var mode: LightMode
    var hue: Double          // 0...360
    var saturation: Double   // 0...1
    var kelvin: Int          // clamped to device range
    var brightness: Double   // 0.01...1
    var sceneID: String?     // nil when values do not match a scene
}

struct Scene { let id: String; let name: String; let state: LightState }
```

Scenes store a full state. The design does not specify scene brightness. Default to storing 100% for Romantic, Party, Gaming, Developer unless the user says otherwise, and show the values in a place the user can change later.

## Behavior rules the design implies

- UI is optimistic: update the controls immediately, send to the device in the background.
- While dragging, send at most 5 to 10 updates per second and always send the final value on release. Never flood the bulb.
- Status line: "Connected" only after a successful status read or write. Otherwise show a connecting or unreachable state (not designed, see below).
- Mode toggle changes the device mode, not just the visible controls.
- Brightness is separate from the wheel color: wheel value is always 1.
- Kelvin range comes from the device. The "2000K to 6500K" labels in the designs are placeholders.
- Kelvin to device value: Tuya white temperature is a device range, not literally Kelvin. Add a calibration or lookup for the user's bulb and verify visually that 2700K looks warmer than 6500K. Do not assume the mapping is linear.
- Color and brightness commands: prefer the library's percentage helpers over raw values, and test against the real bulb.

## Menu bar icon decision

The design shows a bulb with a small colored dot for the light's current color. Template images are tinted by the system and cannot hold color. Options:
1. Non-template image with a colored dot. Matches the design, does not adapt to the menu bar tint.
2. Template bulb only, with filled vs outline for on vs off. Adapts perfectly, loses the dot.

Implement option 1 first because it is the design. Make it a one-line switch to option 2. Tell the user what you saw on a light and a dark menu bar.

## Milestones

1. **Shell.** Menu bar item opens the popover. Static layout from `DESIGN.md` using the fake controller. Matches `designs.html` side by side.
2. **Controls.** Working wheel, temperature slider, brightness slider, mode toggle, power switch, scenes, all driving `LightState`. Popover height animates between modes.
3. **Device.** Tuya `LightController`, first run setup for device ID, local key and IP, secrets in the Keychain (never in the repo or in plain files), connection status.
4. **Polish.** Menu bar icon states, error and disconnected states, keyboard and VoiceOver support, Reduce Motion, persistence of last state and scenes.

Stop and show the user after milestones 1 and 3.

## Acceptance criteria

- Popover is 360 wide with the tokens and measurements in `DESIGN.md`, in dark appearance.
- Dragging the wheel moves the puck under the pointer and the bulb color follows within a second.
- Switching to White shows the temperature slider with the current Kelvin inside the thumb and the right device range at the ends.
- Brightness never goes below 1% and the sun icon stays visible at low values.
- The selected scene ring appears only when state matches a scene, and disappears after a manual change.
- Menu bar icon shows off, on-color and on-white as in `designs.html`.
- No command is sent more than about 10 times per second.
- Local key and device ID are stored in the Keychain.
- All controls are reachable by keyboard and have accessibility labels.

## Risks and things to ask the user

- Which exact bulb, and its firmware protocol version.
- Whether a Python helper is acceptable, or the app must be pure Swift.
- Scene brightness values, and what "Party" does (static multicolor, or a cycle).
- Whether the White tab should show only white scenes.
- What the popover should look like with the light off, and when the device is unreachable.
- Distribution: personal use only, or signed and notarized for others.

## Do not

- Add screen sync, multiple lights, or any feature not in `DESIGN.md`.
- Copy the Windows specific code from the reference repo.
- Commit the bulb's local key, device ID or IP.
- Invent visual values. If something is missing from `DESIGN.md`, ask or choose the most conservative native control and note it.
