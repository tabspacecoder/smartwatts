# Tuya key extraction for Wipro / Smart Life devices (one-time)

Wipro and Smart Life Wi-Fi devices speak the Tuya LAN protocol. Once you fetch each device's
per-device **local key**, all control and monitoring happen locally over the LAN with no cloud
dependency.

## Recommended: Smart Life QR login (no `iot.tuya.com` project or trial needed)

This uses Tuya's official open-source `tuya-device-sharing-sdk` (the same QR flow Home Assistant
uses), so you don't need an `iot.tuya.com` developer project or an active IoT Core subscription.

1. In the **Smart Life** app, find your **User Code**:
   **Me → Settings (gear icon) → Account and Security → User Code**.
2. Install dependencies once in `.venv` (if not already installed):
   ```bash
   .venv/bin/python -m pip install tuya-device-sharing-sdk cryptography qrcode pillow
   ```
3. Run the QR key fetcher from the repo root:
   ```bash
   .venv/bin/python pull_keys_qr.py --user-code <YOUR_USER_CODE> --scan
   ```
4. A QR code is printed in the terminal and opened as `/tmp/tuya-qr.png`. Scan it with the
   **Smart Life** app (**Me → top-right scanner icon**) and confirm.
5. The script writes all paired lights and plugs (including `id`, `key`, `category`, `ip`, and
   local datapoint mappings) to `devices.json` (gitignored, mode `600`) and saves your sharing
   session to `.tuya-sharing-session.json` (also gitignored) so later runs don't need a new scan.

> **Note:** On a different subnet (away from home), omit `--scan` to fetch keys from your Smart Life
> account first, then run `--scan` once you're back on your home Wi-Fi to fill in local LAN IPs.

---

## Alternative: Tuya Developer Project (`iot.tuya.com`)

If you prefer the `iot.tuya.com` developer portal (`tinytuya wizard`) instead:

### 1. Create the developer project (browser)
1. Go to https://iot.tuya.com and sign up (separate account from your Wipro app login).
2. Cloud → Development → **Create Cloud Project**
   - Industry: **Smart Home**
   - Development method: **Smart Home**
   - Data Center: **India** ← must match where your Wipro account is; wrong DC = empty device list
3. Open the project → **Service API / Authorization** tab → enable (free):
   - IoT Core
   - Authorization
   - Smart Home Scene Linkage
4. Project Overview tab → copy **Access ID (Client ID)** and **Access Secret (Client Secret)**.

## 2. Link your Wipro app account (QR)
1. In the project: **Devices → Link App Account → Add App Account**. A QR appears; it expires
   within a minute or two, so have the phone ready first.
2. Open the **Wipro Next Smart Home app**, tap the scanner icon (top-right of the home
   screen, the in-app Tuya scanner, not the phone camera), scan the QR, and confirm.
3. The bulb should now appear under the project's device list. Note its **Device ID**.

## 3. Store the credentials on disk (do NOT paste them into chat)
```bash
cd ~/Documents/Projects/lightctl
# create tuya-creds.json with your real values:
# {"api_id": "...", "api_secret": "...", "region": "in"}
```
Then say "creds are in" and I'll run the wizard, pull the local key, and flash the bulb
as a smoke test. The files in this folder are gitignored, so the key never leaves the Mac.

## Troubleshooting
- **No devices after linking** → wrong Data Center (try India first, then Central Europe /
  Western America), or the link didn't confirm in the app.
- **Wrong DC fix** → you can't change a project's DC; create a new project with the right one.
- **Fallback (last resort)**: if the Wipro account refuses to link, the alternative is pairing
  the bulb afresh in the **Smart Life** app (India region) and linking that. This removes the
  device from the Wipro app, so try it only if the QR route fails.
- **Key stops working later** → the local key is regenerated when the bulb is re-paired; rerun
  the wizard after any reset.
