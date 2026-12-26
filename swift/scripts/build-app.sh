#!/usr/bin/env bash
# Builds SmartWatts.app (menu-bar app) and smartwatts (CLI) in release mode.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd .. && pwd)"

VERSION="1.0.1"
APP="build/SmartWatts.app"

swift build -c release --product SmartWatts
swift build -c release --product swctl
BIN="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/SmartWatts" "$APP/Contents/MacOS/SmartWatts"
cp "$BIN/swctl" build/swctl

if [[ -f "$REPO_ROOT/assets/AppIcon.icns" ]]; then
  cp "$REPO_ROOT/assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>SmartWatts</string>
  <key>CFBundleDisplayName</key><string>SmartWatts</string>
  <key>CFBundleIdentifier</key><string>dev.smartwatts.menubar</string>
  <key>CFBundleExecutable</key><string>SmartWatts</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSLocalNetworkUsageDescription</key>
  <string>SmartWatts talks to your Tuya-compatible lights and smart plugs directly over your local network.</string>
  <key>NSAudioCaptureUsageDescription</key>
  <string>The Music scene follows the beat of what your Mac is playing. Audio is analysed on this Mac and never stored or sent.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Built $APP and build/swctl"
