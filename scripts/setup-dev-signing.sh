#!/usr/bin/env bash
# One-time setup: give Loopa DEVELOPMENT builds a PERSISTENT local code-signing
# identity so macOS Keychain recognizes every rebuild as the same application
# and stops re-prompting for access to `dev.loopa.spotify`.
#
#   ./scripts/setup-dev-signing.sh
#
# Why this is needed
# ------------------
# `swift build` emits an ad-hoc (linker-signed) binary whose *designated
# requirement* is `cdhash H"..."` — pinned to the exact bytes of the binary.
# Every real source change changes the cdhash, so the designated requirement
# changes too, and macOS Keychain treats each rebuild as a brand-new app: the
# "Always Allow" you granted last time no longer matches, so it asks again.
#
# Signing with a STABLE identity changes the designated requirement to
# `identifier "dev.loopa.app" and certificate leaf = H"<cert>"`, which is
# invariant across ordinary rebuilds. Keychain then recognizes every future
# build as the same application.
#
# What this creates
# -----------------
# A dedicated login-independent keychain holding one self-signed **Code Signing**
# certificate named "Loopa Development". No Apple account, no Developer ID, no
# network. The keychain password below is intentionally NOT a secret: it guards
# only this throwaway dev-signing certificate. Your Spotify tokens stay in your
# normal login Keychain and are never touched by this script.
#
# Because the identity lives in its own keychain with a known password and a
# codesign partition-list grant, `codesign` can use it non-interactively — you
# will NOT be asked for your Mac password on every rebuild.
#
# Safe to re-run: it no-ops if the identity already exists.
#
# To undo everything this created:
#   security delete-keychain "$HOME/Library/Keychains/loopa-dev.keychain-db"
set -euo pipefail

IDENTITY_NAME="Loopa Development"
KEYCHAIN="$HOME/Library/Keychains/loopa-dev.keychain-db"
KEYCHAIN_PASSWORD="loopa-dev"          # non-secret; guards only a self-signed dev cert
BUNDLE_ID="dev.loopa.app"

# ---- Fast idempotent check -------------------------------------------------
# NOTE: use `find-identity` WITHOUT `-v`. A self-signed cert is untrusted
# (CSSMERR_TP_NOT_TRUSTED), so `-v` ("valid only") hides it — but codesign can
# still sign with it. The plain listing is the correct existence check.
if [ -f "$KEYCHAIN" ] \
   && security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "$IDENTITY_NAME"; then
  echo "✓ Dev signing identity '$IDENTITY_NAME' is already set up. Nothing to do."
  echo "  (Delete $KEYCHAIN to start over.)"
  exit 0
fi

echo "Setting up a persistent local code-signing identity for Loopa dev builds…"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# ---- 1. Self-signed Code Signing certificate (portable openssl) ------------
# A config file (rather than -addext) keeps this working on both the system
# LibreSSL and a Homebrew OpenSSL 3.
cat > "$WORK/req.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = $IDENTITY_NAME
O  = Loopa
[v3]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/req.cnf" >/dev/null 2>&1

# PKCS#12 bundle. OpenSSL 3 defaults to an algorithm macOS `security import`
# cannot read, so use -legacy when the flag exists (LibreSSL neither has nor
# needs it).
LEGACY=""
if openssl pkcs12 -help 2>&1 | grep -q -- '-legacy'; then LEGACY="-legacy"; fi
# shellcheck disable=SC2086
openssl pkcs12 -export $LEGACY -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -name "$IDENTITY_NAME" -out "$WORK/identity.p12" -passout pass:"$KEYCHAIN_PASSWORD" >/dev/null 2>&1

# ---- 2. Dedicated keychain -------------------------------------------------
# Recreate cleanly if a stale one exists without the identity.
security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"                 # no auto-lock timeout
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"

# Import the identity and pre-authorize codesign to use its private key.
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$KEYCHAIN_PASSWORD" \
  -T /usr/bin/codesign >/dev/null 2>&1
# Partition list uses the known keychain password, so codesign never prompts.
security set-key-partition-list -S apple-tool:,apple:,codesign: \
  -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null 2>&1

# ---- 3. Put the keychain on the search list (preserving existing) ----------
# Without this, `codesign -s "Loopa Development"` can't find the identity.
EXISTING="$(security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')"
if ! printf '%s\n' "$EXISTING" | grep -qxF "$KEYCHAIN"; then
  # shellcheck disable=SC2086
  security list-keychains -d user -s "$KEYCHAIN" $EXISTING
fi

# ---- 4. Verify -------------------------------------------------------------
if security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "$IDENTITY_NAME"; then
  echo "✓ Created signing identity '$IDENTITY_NAME' (bundle id $BUNDLE_ID)."
  echo "  Keychain: $KEYCHAIN"
  echo ""
  echo "Now run ./scripts/dev-run.sh as usual. The FIRST launch of the newly"
  echo "signed build will prompt once for Keychain access to dev.loopa.spotify —"
  echo "click \"Always Allow\". Subsequent rebuilds will not prompt again."
else
  echo "error: identity creation appeared to fail — '$IDENTITY_NAME' not found in $KEYCHAIN." >&2
  exit 1
fi
