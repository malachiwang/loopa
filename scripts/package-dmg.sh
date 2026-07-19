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
# Signing (optional, no secrets in this script — identities live in Keychain):
#   CODESIGN_IDENTITY="Developer ID Application: …" ./scripts/package-dmg.sh
#     → signs the app with hardened runtime and stamps LoopaSignedBuild=true
#       so the app can honestly report itself as a signed build.
#
# Notarization (optional, requires CODESIGN_IDENTITY and a notarytool
# keychain profile created with `xcrun notarytool store-credentials`):
#   CODESIGN_IDENTITY="…" NOTARY_PROFILE=loopa ./scripts/package-dmg.sh
#     → submits the DMG, waits for Apple's verdict, staples on Accepted,
#       and fails hard on anything else. No verdict, no success message.
#
# Without any of that, the build stays ad-hoc signed and this script says so
# honestly — Gatekeeper will warn once on first open.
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

if [ -n "${NOTARY_PROFILE:-}" ] && [ -z "${CODESIGN_IDENTITY:-}" ]; then
  echo "error: NOTARY_PROFILE is set but CODESIGN_IDENTITY is not." >&2
  echo "       Apple will not notarize an ad-hoc build — set a Developer ID identity first." >&2
  exit 1
fi

if [ -n "${CODESIGN_IDENTITY:-}" ]; then
  echo "Signing with identity: $CODESIGN_IDENTITY"
  # Let the app report itself honestly as a signed build; stamp before
  # signing so the signature covers the claim.
  /usr/libexec/PlistBuddy -c "Set :LoopaSignedBuild true" "$APP/Contents/Info.plist"
  codesign --force --deep --options runtime -s "$CODESIGN_IDENTITY" "$APP"
  codesign --verify --deep --strict "$APP"
  echo "Signature verified."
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

if [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "Submitting to Apple notarization (profile: ${NOTARY_PROFILE})…"
  if ! OUTPUT=$(xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1); then
    echo "$OUTPUT" | tail -5 >&2
    echo "error: notarization submission failed. The DMG is signed but NOT notarized." >&2
    exit 1
  fi
  if echo "$OUTPUT" | grep -q "status: Accepted"; then
    xcrun stapler staple "$DMG"
    echo "Notarized and stapled."
  else
    echo "$OUTPUT" | tail -5 >&2
    echo "error: Apple did not accept the submission — the DMG is NOT notarized." >&2
    exit 1
  fi
elif [ -n "${CODESIGN_IDENTITY:-}" ]; then
  echo "note: signed but not notarized — set NOTARY_PROFILE to submit to Apple."
fi

echo "Built $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
echo "SHA-256: $(shasum -a 256 "$DMG" | cut -d' ' -f1)"

if [ "${1:-}" = "--publish" ]; then
  mkdir -p web/public/downloads
  cp "$DMG" "web/public/downloads/Loopa-${VERSION}.dmg"
  echo "Published to web/public/downloads/Loopa-${VERSION}.dmg — the website download button is now live."
fi
