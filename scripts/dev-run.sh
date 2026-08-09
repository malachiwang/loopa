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
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

BIN=.build/release/loopa
if [ ! -x "$BIN" ]; then
  echo "error: $BIN missing after a successful build — check the swift build output above." >&2
  exit 1
fi

exec "$BIN" "$@"
