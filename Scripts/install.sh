#!/bin/bash
# Usage: Scripts/install.sh [--no-launch] [--skip-build]
#
# Builds the bundle (bundle.sh), checks it, quits the running copy of Cupo that it is about to
# replace, copies build/Cupo.app to ${CUPO_INSTALL_DIR:-/Applications} and opens it. Other
# processes named Cupo, such as a development build, are left running. --skip-build reuses an
# existing build/Cupo.app; --no-launch installs without opening the app.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/env.sh"

fail() {
  echo "error: $*" >&2
  exit 1
}

LAUNCH=1
SKIP_BUILD=0
for argument in "$@"; do
  case "$argument" in
    --no-launch) LAUNCH=0 ;;
    --skip-build) SKIP_BUILD=1 ;;
    *)
      echo "usage: Scripts/install.sh [--no-launch] [--skip-build]" >&2
      exit 2
      ;;
  esac
done

APP="$CUPO_ROOT/build/Cupo.app"
if [[ "$SKIP_BUILD" -eq 1 && -d "$APP" ]]; then
  echo "Reusing $APP (--skip-build)."
else
  "$SCRIPT_DIR/bundle.sh"
fi
"$SCRIPT_DIR/check-bundle.sh" "$APP"

install_dir="${CUPO_INSTALL_DIR:-/Applications}"
if ! { mkdir -p "$install_dir" 2>/dev/null && [[ -w "$install_dir" ]]; }; then
  echo "$install_dir is not writable; installing to ~/Applications instead."
  install_dir="$HOME/Applications"
  mkdir -p "$install_dir" || fail "could not create $install_dir"
fi
# The physical path is the one the process table reports for a running copy.
install_dir="$(cd "$install_dir" && pwd -P)"

dest="$install_dir/Cupo.app"
dest_executable="$dest/Contents/MacOS/Cupo"

# Lists the PIDs of the processes that run the executable of the copy at $dest. The match is on the
# executable path, not the process name, so a development build or a copy elsewhere keeps running.
installed_copy_pids() {
  local pid path
  while read -r pid path; do
    if [[ "$path" == "$dest_executable" ]]; then
      printf '%s\n' "$pid"
    fi
  done < <(ps -axo pid=,comm=)
}

# Waits up to five seconds for every PID listed in $1 to exit; returns 1 if one is still running.
wait_for_exit() {
  local waited=0 pid running
  while :; do
    running=0
    while read -r pid; do
      if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
        running=1
      fi
    done <<< "$1"
    [[ "$running" -eq 0 ]] && return 0
    [[ "$waited" -lt 10 ]] || return 1
    sleep 0.5
    waited=$((waited + 1))
  done
}

quit_installed_copy() {
  local pids targets others asked=0 pid
  pids="$(installed_copy_pids)"
  [[ -n "$pids" ]] || return 0
  echo "Quitting the running copy at $dest."

  targets="$(printf '%s\n' "$pids" | wc -l | tr -d ' ')"
  others="$(pgrep -x Cupo 2>/dev/null | wc -l | tr -d ' ' || true)"
  # AppleScript addresses the application by its bundle identifier, which every copy of Cupo
  # shares. It is asked only when this copy is the only Cupo process; otherwise it could quit
  # another copy, so the PIDs are signalled instead. A quit event sent to a closed app would
  # launch it just to quit it, so the app must be reported as running first.
  if [[ "$others" -eq "$targets" ]] \
    && [[ "$(osascript -e 'application id "net.fnxlabs.cupo" is running' 2>/dev/null || true)" == "true" ]]; then
    # Bounded: AppleScript waits two minutes for a reply by default, which would stall on a hung Cupo.
    osascript -e 'with timeout of 5 seconds' -e 'tell application id "net.fnxlabs.cupo" to quit' \
      -e 'end timeout' >/dev/null 2>&1 || true
    asked=1
  fi
  if [[ "$asked" -eq 1 ]] && wait_for_exit "$pids"; then
    return 0
  fi

  # Terminate exactly the processes found above, and no others.
  while read -r pid; do
    if [[ -n "$pid" ]]; then
      kill -TERM "$pid" 2>/dev/null || true
    fi
  done <<< "$pids"
  wait_for_exit "$pids" || fail "the copy at $dest is still running; quit it and run this again"
}
quit_installed_copy

staging="$install_dir/.Cupo.app.installing"
previous="$install_dir/.Cupo.app.previous"
# A run killed between the two moves leaves the old app at $previous with nothing at $dest.
# Put it back before anything is discarded, so it is never the only copy that gets deleted.
if [[ -e "$previous" && ! -e "$dest" ]]; then
  mv "$previous" "$dest" || fail "could not restore the previous Cupo.app from $previous"
fi
rm -rf "$staging" "$previous"
trap 'rm -rf "$staging"' EXIT

echo "Copying the bundle to $dest."
ditto "$APP" "$staging" || fail "could not copy the bundle to $install_dir"
# The copy is checked before it replaces the installed app, so a bad copy never lands.
"$SCRIPT_DIR/check-bundle.sh" "$staging"

# The installed app is renamed aside rather than deleted, so a failed move can be undone.
if [[ -e "$dest" ]]; then
  mv "$dest" "$previous" || fail "could not set the installed Cupo.app aside in $install_dir"
fi
if ! mv "$staging" "$dest"; then
  if [[ -e "$previous" ]] && ! mv "$previous" "$dest"; then
    fail "could not move the new bundle into $install_dir; the previous Cupo.app is still at $previous"
  fi
  fail "could not move the new bundle into $install_dir"
fi
# Refresh LaunchServices registration so macOS picks up the updated bundle cleanly.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$dest" >/dev/null 2>&1 || true
# The new app is already in place, so a leftover old copy is reported rather than failing the run.
rm -rf "$previous" || echo "warning: could not remove the old copy at $previous" >&2
echo "Installed $dest."

if [[ "$LAUNCH" -eq 1 ]]; then
  open "$dest"
fi
