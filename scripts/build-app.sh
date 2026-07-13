#!/usr/bin/env bash
# Builds a release binary and wraps it in a minimal Loopa.app bundle
# (menu-bar only, no Dock icon) under dist/.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(cat VERSION)
swift build -c release

APP="dist/Loopa.app"
BIN=".build/release/loopa"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/loopa"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>loopa</string>
	<key>CFBundleIdentifier</key>
	<string>dev.loopa.app</string>
	<key>CFBundleName</key>
	<string>Loopa</string>
	<key>CFBundleDisplayName</key>
	<string>Loopa</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>__VERSION__</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>13.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>SpotifyClientID</key>
	<string>__SPOTIFY_CLIENT_ID__</string>
</dict>
</plist>
PLIST

sed -i '' "s/__VERSION__/${VERSION}/" "$APP/Contents/Info.plist"
sed -i '' "s/__SPOTIFY_CLIENT_ID__/${SPOTIFY_CLIENT_ID:-}/" "$APP/Contents/Info.plist"

codesign --force -s - "$APP" >/dev/null 2>&1 || true

echo "Built $APP"
echo "Launch it:        open $APP"
echo "CLI (same binary): $APP/Contents/MacOS/loopa status"
echo "Tip: the hook snippet in the popover always points at whichever binary is running."
