#!/bin/bash
# Usage: Scripts/bundle.sh [--open]
#
# Builds the release binaries and assembles build/Cupo.app from scratch, signs it with a
# persistent code-signing identity (preserving macOS Full Disk Access, Keychain ACLs, and
# Login Items across rebuilds; falling back to ad-hoc signing only in CI or when
# CUPO_CODESIGN_IDENTITY=- is explicitly set) and verifies it with check-bundle.sh.
# CUPO_VERSION (default 1.0.0) and CUPO_BUILD (default the current YYYYMMDDHHMM) stamp
# the version keys of the bundle's Info.plist.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/env.sh"

fail() {
  echo "error: $*" >&2
  exit 1
}

OPEN_AFTER=0
for argument in "$@"; do
  case "$argument" in
    --open) OPEN_AFTER=1 ;;
    *)
      echo "usage: Scripts/bundle.sh [--open]" >&2
      exit 2
      ;;
  esac
done

VERSION="${CUPO_VERSION:-1.0.0}"
BUILD_NUMBER="${CUPO_BUILD:-$(date +%Y%m%d%H%M)}"
dotted_numbers='^[0-9]+(\.[0-9]+)*$'
[[ "$VERSION" =~ $dotted_numbers ]] \
  || fail "CUPO_VERSION must be dotted numbers such as 1.0.0, not '$VERSION'"
[[ "$BUILD_NUMBER" =~ $dotted_numbers ]] \
  || fail "CUPO_BUILD must be dotted numbers such as 202610111200, not '$BUILD_NUMBER'"

APP="$CUPO_ROOT/build/Cupo.app"
PROBE="$CUPO_ROOT/build/cupo-probe"

echo "Building the release binaries."
"$SCRIPT_DIR/build.sh" release || fail "the release build failed"

BIN_DIR="$(cd "$CUPO_ROOT" && swift build -c release --show-bin-path)" \
  || fail "could not find the release output folder"
[[ -x "$BIN_DIR/Cupo" ]] || fail "the release build did not produce $BIN_DIR/Cupo"
[[ -x "$BIN_DIR/cupo-probe" ]] || fail "the release build did not produce $BIN_DIR/cupo-probe"

echo "Assembling $APP."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" \
  || fail "could not create $APP"
cp "$BIN_DIR/Cupo" "$APP/Contents/MacOS/Cupo" || fail "could not copy the Cupo executable"
chmod 755 "$APP/Contents/MacOS/Cupo"
cp "$CUPO_ROOT/Resources/Info.plist" "$APP/Contents/Info.plist" \
  || fail "could not copy Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist" \
  || fail "could not stamp the version into Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist" \
  || fail "could not stamp the build number into Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo" || fail "could not write PkgInfo"
cp "$CUPO_ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns" \
  || fail "could not copy AppIcon.icns"
for lproj in "$CUPO_ROOT"/Resources/*.lproj; do
  [[ -d "$lproj" ]] || continue
  cp -R "$lproj" "$APP/Contents/Resources/" || fail "could not copy $(basename "$lproj")"
done

cp "$BIN_DIR/cupo-probe" "$PROBE" || fail "could not copy cupo-probe to build/"
chmod 755 "$PROBE"

SIGN_KEYCHAIN=""
resolve_signing_identity() {
  # 1. Explicit override (supports "-" for explicit ad-hoc signing).
  if [[ -n "${CUPO_CODESIGN_IDENTITY:-}" ]]; then
    if [[ -n "${CUPO_CODESIGN_KEYCHAIN:-}" && -f "${CUPO_CODESIGN_KEYCHAIN}" ]]; then
      SIGN_KEYCHAIN="$CUPO_CODESIGN_KEYCHAIN"
    fi
    printf '%s\n' "$CUPO_CODESIGN_IDENTITY"
    return 0
  fi

  # 2. Any valid Apple-issued signing certificate (prefer Developer ID Application).
  local apple_sha1
  apple_sha1="$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '
        /Developer ID Application:/ && $2 ~ /^[0-9A-Fa-f]{40}$/ { print $2; found=1; exit }
        /Apple Development:/ && $2 ~ /^[0-9A-Fa-f]{40}$/ && !dev { dev=$2 }
        END { if (!found && dev) print dev }
      ' || true)"
  if [[ -n "$apple_sha1" ]]; then
    printf '%s\n' "$apple_sha1"
    return 0
  fi

  # 3. Persistent "Cupo Local Signing" identity (dedicated signing keychain or login keychain; non-CI).
  if [[ "${GITHUB_ACTIONS:-}" != "true" && "${CI:-}" != "true" ]]; then
    local signing_kc="${CUPO_CODESIGN_KEYCHAIN:-$HOME/Library/Keychains/cupo-signing.keychain-db}"
    local login_kc="$HOME/Library/Keychains/login.keychain-db"
    if [[ ! -f "$login_kc" && -f "$HOME/Library/Keychains/login.keychain" ]]; then
      login_kc="$HOME/Library/Keychains/login.keychain"
    fi

    # Ensure identity exists and dedicated keychain is unlocked via setup-signing.sh.
    if [[ -x "$SCRIPT_DIR/setup-signing.sh" ]]; then
      "$SCRIPT_DIR/setup-signing.sh" >&2 || true
    fi

    local local_sha1=""
    if [[ -f "$signing_kc" ]]; then
      local_sha1="$(security find-identity -p codesigning "$signing_kc" 2>/dev/null \
        | awk 'index($0, "\"Cupo Local Signing\"") > 0 && $2 ~ /^[0-9A-Fa-f]{40}$/ { print $2; exit }' || true)"
      if [[ -n "$local_sha1" ]]; then
        SIGN_KEYCHAIN="$signing_kc"
        printf '%s\n' "$local_sha1"
        return 0
      fi
    fi

    if [[ -f "$login_kc" ]]; then
      local_sha1="$(security find-identity -p codesigning "$login_kc" 2>/dev/null \
        | awk 'index($0, "\"Cupo Local Signing\"") > 0 && $2 ~ /^[0-9A-Fa-f]{40}$/ { print $2; exit }' || true)"
      if [[ -n "$local_sha1" ]]; then
        SIGN_KEYCHAIN="$login_kc"
        printf '%s\n' "$local_sha1"
        return 0
      fi
    fi
  fi

  # 4. Fallback to ad-hoc signing (headless CI or unavailable keychain).
  printf '%s\n' "-"
}

SIGN_IDENTITY="$(resolve_signing_identity)"
# Re-resolve SIGN_KEYCHAIN in the parent shell (command substitution runs in a subshell).
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  if [[ -n "${CUPO_CODESIGN_KEYCHAIN:-}" && -f "${CUPO_CODESIGN_KEYCHAIN}" ]]; then
    SIGN_KEYCHAIN="$CUPO_CODESIGN_KEYCHAIN"
  elif [[ -f "$HOME/Library/Keychains/cupo-signing.keychain-db" ]]; then
    cupo_kc_ids="$(security find-identity -p codesigning "$HOME/Library/Keychains/cupo-signing.keychain-db" 2>/dev/null || true)"
    if grep -Fq "$SIGN_IDENTITY" <<< "$cupo_kc_ids"; then
      SIGN_KEYCHAIN="$HOME/Library/Keychains/cupo-signing.keychain-db"
    fi
  fi
fi

CODESIGN_ARGS=(--force --sign "$SIGN_IDENTITY")
if [[ -n "$SIGN_KEYCHAIN" ]]; then
  CODESIGN_ARGS+=(--keychain "$SIGN_KEYCHAIN")
fi

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "Signing ad hoc (CI/override)."
else
  echo "Signing with persistent identity: $SIGN_IDENTITY"
fi
codesign "${CODESIGN_ARGS[@]}" --identifier net.fnxlabs.cupo "$APP" \
  || fail "code signing $APP failed"
codesign "${CODESIGN_ARGS[@]}" --identifier net.fnxlabs.cupo-probe "$PROBE" \
  || fail "code signing $PROBE failed"

DESIGNATED_REQ="$(codesign -dr - "$APP" 2>&1 | grep -E 'designated =>' || true)"
if [[ "$DESIGNATED_REQ" == *"certificate"* && "$DESIGNATED_REQ" != *"cdhash"* ]]; then
  echo "Signing identity is STABLE (certificate-bound -> preserves macOS Full Disk Access & Keychain ACLs across rebuilds)."
else
  echo "Signing identity is AD-HOC (cdhash -> macOS TCC permissions reset on rebuild)."
fi

"$SCRIPT_DIR/check-bundle.sh" "$APP"

echo "Bundle ready: $APP ($(du -sh "$APP" | cut -f1))"

if [[ "$OPEN_AFTER" -eq 1 ]]; then
  open "$APP"
fi
