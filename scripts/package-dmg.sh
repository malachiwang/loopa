#!/usr/bin/env bash
# Packages dist/Loopa.app into a distributable .dmg using macOS-native tools.
#
#   ./scripts/build-app.sh      # builds dist/Loopa.app (run first, or let this script do it)
#   ./scripts/package-dmg.sh    # produces dist/Loopa-<VERSION>.dmg
#
# Optional:
#   ./scripts/package-dmg.sh --publish   # also copies the dmg to web/public/downloads/
#                                        # so the website's download button goes live
#
# Signing: if CODESIGN_IDENTITY is set (a "Developer ID Application: ..."
# identity), the app is signed with it. Otherwise the build stays ad-hoc
# signed and this script says so honestly — no paid account required.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(cat VERSION)
APP="dist/Loopa.app"
DMG="dist/Loopa-${VERSION}.dmg"

if [ ! -d "$APP" ]; then
  echo "dist/Loopa.app not found — building it first."
  ./scripts/build-app.sh
fi
if [ ! -d "$APP" ]; then
  echo "error: $APP still missing after build. Aborting." >&2
  exit 1
fi

if [ -n "${CODESIGN_IDENTITY:-}" ]; then
  echo "Signing with identity: $CODESIGN_IDENTITY"
  codesign --force --deep --options runtime -s "$CODESIGN_IDENTITY" "$APP"
else
  echo "note: CODESIGN_IDENTITY not set — this is an unsigned (ad-hoc) dev build."
  echo "      Gatekeeper will warn on first open. Fine for private distribution."
fi

STAGING=$(mktemp -d)
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP" "$STAGING/Loopa.app"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create -volname "Loopa ${VERSION}" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
echo "Built $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"

if [ "${1:-}" = "--publish" ]; then
  mkdir -p web/public/downloads
  cp "$DMG" "web/public/downloads/Loopa-${VERSION}.dmg"
  echo "Published to web/public/downloads/Loopa-${VERSION}.dmg — the website download button is now live."
fi
