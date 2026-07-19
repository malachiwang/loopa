#!/usr/bin/env bash
# Builds a release binary and wraps it in a Loopa.app bundle (menu-bar only,
# no Dock icon) under dist/, with a generated icon and honest metadata:
#   - CFBundleShortVersionString from the VERSION file
#   - CFBundleVersion from the git commit count
#   - LoopaSignedBuild=false (package-dmg.sh flips it when actually signing)
# Fails loudly if the compiled version fallback drifts from VERSION.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(cat VERSION)
BUILD_NUMBER=$(git rev-list --count HEAD 2>/dev/null || echo 0)
YEAR=$(date +%Y)

swift build -c release

BIN=".build/release/loopa"

# Anti-drift check: the binary's compiled fallback must agree with VERSION.
BIN_VERSION=$("$BIN" version | awk '{print $2}')
if [ "$BIN_VERSION" != "$VERSION" ]; then
  echo "error: VERSION file says ${VERSION} but the binary reports ${BIN_VERSION}." >&2
  echo "       Update LoopaVersion.fallback in Sources/Loopa/LoopaVersion.swift to match VERSION." >&2
  exit 1
fi

APP="dist/Loopa.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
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
	<string>__BUILD__</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>LSMinimumSystemVersion</key>
	<string>13.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHumanReadableCopyright</key>
	<string>© __YEAR__ The Loopa project — reverse Strava for engineers.</string>
	<key>LoopaSignedBuild</key>
	<false/>
	<key>SpotifyClientID</key>
	<string>__SPOTIFY_CLIENT_ID__</string>
</dict>
</plist>
PLIST

sed -i '' "s/__VERSION__/${VERSION}/" "$APP/Contents/Info.plist"
sed -i '' "s/__BUILD__/${BUILD_NUMBER}/" "$APP/Contents/Info.plist"
sed -i '' "s/__YEAR__/${YEAR}/" "$APP/Contents/Info.plist"
sed -i '' "s/__SPOTIFY_CLIENT_ID__/${SPOTIFY_CLIENT_ID:-}/" "$APP/Contents/Info.plist"

# Generated icon: drawn from the logo geometry at build time, never committed.
ICON_TMP=$(mktemp -d)
trap 'rm -rf "$ICON_TMP"' EXIT
ICONSET="$ICON_TMP/AppIcon.iconset"
if swift scripts/make-icon.swift "$ICONSET" >/dev/null \
   && iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"; then
  echo "App icon generated."
else
  echo "warning: could not generate the app icon — continuing without one." >&2
  rm -f "$APP/Contents/Resources/AppIcon.icns"
fi

codesign --force -s - "$APP" >/dev/null 2>&1 || true

echo "Built $APP (version ${VERSION}, build ${BUILD_NUMBER}, ad-hoc signed)"
echo "Launch it:        open $APP"
echo "CLI (same binary): $APP/Contents/MacOS/loopa status"
echo "Tip: the hook snippet in the popover always points at whichever binary is running."
