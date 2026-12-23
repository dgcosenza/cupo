#!/bin/bash
# Usage: Scripts/setup-signing.sh
#
# Idempotently ensures a persistent local code-signing identity ("Cupo Local Signing",
# or CUPO_CODESIGN_IDENTITY if set) exists and is unlocked for non-interactive codesign.
#
# Uses a dedicated per-user signing keychain (~/Library/Keychains/cupo-signing.keychain-db,
# protected by a random passphrase stored in login.keychain-db) so `security set-key-partition-list`
# can authorize `/usr/bin/codesign` (`apple-tool:,apple:,codesign:`) non-interactively with
# zero sudo and zero SecurityAgent GUI prompts, even after a reboot.
#
# Signing local builds with a persistent certificate gives Cupo.app a stable Designated
# Requirement (certificate-bound instead of a per-build ad-hoc cdhash), so macOS Full Disk
# Access (Chrome cookies for Gemini), Keychain ACLs, Notifications, and Login Items survive
# future rebuilds and reinstalls without re-approval.
#
# No-op in headless CI (GITHUB_ACTIONS=true or CI=true). Never prints private keys or passwords.
set -euo pipefail

fail() {
  echo "error: $*" >&2
  exit 1
}

if [[ "${GITHUB_ACTIONS:-}" == "true" || "${CI:-}" == "true" ]]; then
  echo "CI environment detected; skipping local code-signing certificate creation."
  exit 0
fi

if [[ "$(uname -s)" != "Darwin" ]]; then
  fail "Scripts/setup-signing.sh is only supported on macOS"
fi

IDENTITY_NAME="${CUPO_CODESIGN_IDENTITY:-Cupo Local Signing}"
if [[ "$IDENTITY_NAME" == "-" ]]; then
  echo "CUPO_CODESIGN_IDENTITY is '-' (ad-hoc); skipping local signing certificate setup."
  exit 0
fi

LOGIN_KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
if [[ ! -f "$LOGIN_KEYCHAIN" && -f "$HOME/Library/Keychains/login.keychain" ]]; then
  LOGIN_KEYCHAIN="$HOME/Library/Keychains/login.keychain"
fi
[[ -f "$LOGIN_KEYCHAIN" ]] || fail "login keychain not found at $LOGIN_KEYCHAIN"

SIGNING_KEYCHAIN="${CUPO_CODESIGN_KEYCHAIN:-$HOME/Library/Keychains/cupo-signing.keychain-db}"
KEYCHAIN_PASS_SERVICE="net.fnxlabs.cupo.local-signing-keychain"
KEYCHAIN_PASS_ACCOUNT="cupo"

OPENSSL_BIN="/usr/bin/openssl"
if [[ ! -x "$OPENSSL_BIN" ]]; then
  OPENSSL_BIN="$(command -v openssl || true)"
fi
[[ -n "$OPENSSL_BIN" && -x "$OPENSSL_BIN" ]] || fail "openssl not found"

find_existing_sha1() {
  local kc="$1"
  [[ -f "$kc" ]] || return 0
  security find-identity -p codesigning "$kc" 2>/dev/null \
    | awk -v name="\"$IDENTITY_NAME\"" '
        index($0, name) > 0 && $2 ~ /^[0-9A-Fa-f]{40}$/ {
          print $2
          exit
        }
      ' || true
}

unlock_signing_keychain() {
  local pass
  pass="$(security find-generic-password \
    -s "$KEYCHAIN_PASS_SERVICE" \
    -a "$KEYCHAIN_PASS_ACCOUNT" \
    -w "$LOGIN_KEYCHAIN" 2>/dev/null || true)"
  if [[ -n "$pass" ]]; then
    security unlock-keychain -p "$pass" "$SIGNING_KEYCHAIN" >/dev/null 2>&1 || true
    unset pass
    return 0
  fi
  return 1
}

# 1. If the identity already exists in the dedicated signing keychain, unlock and reuse it.
EXISTING_SHA1="$(find_existing_sha1 "$SIGNING_KEYCHAIN")"
if [[ -n "$EXISTING_SHA1" ]]; then
  unlock_signing_keychain || true
  echo "Code-signing identity already exists: $IDENTITY_NAME (SHA-1: $EXISTING_SHA1)"
  exit 0
fi

# 2. If the user manually installed this identity in login.keychain-db, reuse it as-is.
LOGIN_SHA1="$(find_existing_sha1 "$LOGIN_KEYCHAIN")"
if [[ -n "$LOGIN_SHA1" ]]; then
  echo "Code-signing identity already exists in login keychain: $IDENTITY_NAME (SHA-1: $LOGIN_SHA1)"
  exit 0
fi

umask 077
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cupo-signing.XXXXXX")"
chmod 700 "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = v3_codesign
prompt = no

[dn]
CN = ${IDENTITY_NAME}
O = FNX Labs

[v3_codesign]
basicConstraints = CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid,issuer
EOF

echo "Creating 10-year local code-signing certificate: $IDENTITY_NAME"
"$OPENSSL_BIN" req \
  -x509 \
  -newkey rsa:2048 \
  -nodes \
  -sha256 \
  -days 3650 \
  -config "$TMP_DIR/cert.cnf" \
  -keyout "$TMP_DIR/signing.key" \
  -out "$TMP_DIR/signing.crt" \
  >/dev/null 2>&1 || fail "openssl failed to generate local code-signing certificate"

# Ephemeral PKCS#12 password and dedicated signing keychain passphrase (never echoed or logged).
CUPO_P12_PASS="$("$OPENSSL_BIN" rand -hex 24)"
export CUPO_P12_PASS

P12_EXPORT_ARGS=(
  pkcs12 -export
  -inkey "$TMP_DIR/signing.key"
  -in "$TMP_DIR/signing.crt"
  -name "$IDENTITY_NAME"
  -out "$TMP_DIR/signing.p12"
  -passout env:CUPO_P12_PASS
)
pkcs12_help="$("$OPENSSL_BIN" pkcs12 -help 2>&1 || true)"
if grep -q -- '-legacy' <<< "$pkcs12_help"; then
  P12_EXPORT_ARGS+=(-legacy)
fi

"$OPENSSL_BIN" "${P12_EXPORT_ARGS[@]}" >/dev/null 2>&1 \
  || fail "openssl failed to package PKCS#12 archive"

# Create dedicated signing keychain (or reuse existing empty one) with passphrase saved in login.keychain-db.
KC_PASS=""
if [[ ! -f "$SIGNING_KEYCHAIN" ]]; then
  KC_PASS="$("$OPENSSL_BIN" rand -hex 24)"
  mkdir -p "$(dirname "$SIGNING_KEYCHAIN")"
  security create-keychain -p "$KC_PASS" "$SIGNING_KEYCHAIN" >/dev/null \
    || fail "could not create signing keychain $SIGNING_KEYCHAIN"
  chmod 600 "$SIGNING_KEYCHAIN"
  security set-keychain-settings "$SIGNING_KEYCHAIN" >/dev/null 2>&1 || true
  security add-generic-password \
    -U \
    -s "$KEYCHAIN_PASS_SERVICE" \
    -a "$KEYCHAIN_PASS_ACCOUNT" \
    -w "$KC_PASS" \
    -T /usr/bin/security \
    "$LOGIN_KEYCHAIN" >/dev/null \
    || fail "could not store signing keychain unlock secret in login keychain"
else
  KC_PASS="$(security find-generic-password \
    -s "$KEYCHAIN_PASS_SERVICE" \
    -a "$KEYCHAIN_PASS_ACCOUNT" \
    -w "$LOGIN_KEYCHAIN" 2>/dev/null || true)"
  [[ -n "$KC_PASS" ]] || fail "existing $SIGNING_KEYCHAIN has no unlock secret in login keychain"
fi

security unlock-keychain -p "$KC_PASS" "$SIGNING_KEYCHAIN" >/dev/null \
  || fail "could not unlock $SIGNING_KEYCHAIN"

security import "$TMP_DIR/signing.p12" \
  -k "$SIGNING_KEYCHAIN" \
  -f pkcs12 \
  -P "$CUPO_P12_PASS" \
  -T /usr/bin/codesign \
  >/dev/null || fail "security import into $SIGNING_KEYCHAIN failed"

# Authorize /usr/bin/codesign via key partition list so local builds never trigger SecurityAgent prompts.
security set-key-partition-list \
  -S apple-tool:,apple:,codesign: \
  -s \
  -k "$KC_PASS" \
  "$SIGNING_KEYCHAIN" >/dev/null \
  || fail "could not configure codesign key partition list on $SIGNING_KEYCHAIN"

unset CUPO_P12_PASS KC_PASS

CREATED_SHA1="$(find_existing_sha1 "$SIGNING_KEYCHAIN")"
if [[ -z "$CREATED_SHA1" ]]; then
  CREATED_SHA1="$("$OPENSSL_BIN" x509 -in "$TMP_DIR/signing.crt" -noout -fingerprint -sha1 \
    | sed 's/^.*=//; s/://g')"
fi

echo "Installed persistent local code-signing identity: $IDENTITY_NAME (SHA-1: $CREATED_SHA1)"
