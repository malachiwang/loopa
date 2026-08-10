#!/usr/bin/env bash
# The one obvious way to run the real menu-bar app during development:
#
#   ./scripts/dev-run.sh          # build + launch the GUI (menu-bar music note)
#   ./scripts/dev-run.sh status   # any arguments are passed to the loopa CLI
#
# Notes:
#   - The executable product is lowercase `loopa` — `swift run Loopa` has
#     never been a thing and fails inside SwiftPM before Loopa's code runs.
#   - Release configuration on purpose: the hook snippets embed the running
#     binary's path, so dev and packaged runs should point at the same kind
#     of binary.
#   - Duplicate launches are safe: the binary holds an exclusive lock, and a
#     second launch just opens the running instance's widget and exits.
#   - Stable code identity: the freshly built binary is signed with a
#     persistent local identity ("Loopa Development") so macOS Keychain
#     recognizes every rebuild as the SAME app and stops re-prompting for
#     access to dev.loopa.spotify. Without this, SwiftPM's ad-hoc signature
#     pins the designated requirement to the binary's cdhash, which changes on
#     every source edit — the cause of the repeated Keychain password dialogs.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

BIN=.build/release/loopa
if [ ! -x "$BIN" ]; then
  echo "error: $BIN missing after a successful build — check the swift build output above." >&2
  exit 1
fi

# --- Stable development code signing ---------------------------------------
IDENTITY="Loopa Development"
KEYCHAIN="$HOME/Library/Keychains/loopa-dev.keychain-db"
KEYCHAIN_PASSWORD="loopa-dev"   # non-secret; guards only the self-signed dev cert

# Ensure the persistent signing identity exists (one-time, non-interactive).
if ! security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "$IDENTITY"; then
  echo "One-time setup: creating a stable local signing identity so macOS Keychain"
  echo "stops re-prompting across rebuilds…"
  ./scripts/setup-dev-signing.sh
fi

# Unlock the dedicated keychain (known password → no Mac-password prompt) and
# sign the fresh binary in place. Same path, same identity every build.
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN" 2>/dev/null || true
if ! codesign --force --sign "$IDENTITY" --identifier dev.loopa.app \
     --keychain "$KEYCHAIN" --timestamp=none "$BIN" 2>/dev/null; then
  echo "error: could not sign $BIN with the '$IDENTITY' identity." >&2
  echo "       Run ./scripts/setup-dev-signing.sh and try again." >&2
  echo "       Refusing to launch an ad-hoc build: its code identity changes on" >&2
  echo "       every rebuild, which makes macOS re-prompt for Keychain access." >&2
  exit 1
fi

exec "$BIN" "$@"
