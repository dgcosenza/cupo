#!/bin/bash
# Renders the app's real windows to PNG files so a change can be checked visually.
#
#   Scripts/dev/snapshot.sh <output prefix> [arguments passed to Cupo…]
#
# Launches the debug build with the given arguments, waits for it to settle,
# saves one PNG per on-screen window (<prefix>-1.png, <prefix>-2.png, …; sheets
# and the menu bar item are separate windows), then quits the app.
# Build first with Scripts/build.sh. The app runs with --background, so it never takes the focus; set
# CUPO_SNAPSHOT_FOREGROUND=1 to leave that flag out. Environment:
#   CUPO_SNAPSHOT_DELAY        seconds to wait before capturing (default 5)
#   CUPO_SNAPSHOT_FOREGROUND   1 to run the app in the foreground, as a person would see it (default 0)
set -euo pipefail
source "$(dirname "$0")/../env.sh"

[[ $# -ge 1 ]] || { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
prefix="$1"
shift

# Snapshots must show synthetic data: a launch without --demo reads the real
# sign-ins and writes the real data folder. Maintainers can override on purpose.
demo=0
for argument in "$@"; do
  [[ "$argument" == "--demo" ]] && demo=1
done
if [[ $demo -ne 1 && "${CUPO_SNAPSHOT_ALLOW_LIVE:-0}" != "1" ]]; then
  echo "error: pass --demo (snapshots must not touch real accounts)" >&2
  exit 2
fi

cd "$CUPO_ROOT"
bin_dir="$("$CUPO_ROOT/Scripts/build.sh" debug --show-bin-path)"
app="$bin_dir/Cupo"
[[ -x "$app" ]] || { echo "error: $app not found — run Scripts/build.sh first" >&2; exit 1; }

tool="$bin_dir/cupo-window-ids"
if [[ ! -x "$tool" || "$CUPO_ROOT/Scripts/dev/window-ids.swift" -nt "$tool" ]]; then
  swiftc -O "$CUPO_ROOT/Scripts/dev/window-ids.swift" -o "$tool"
fi

mkdir -p "$(dirname "$prefix")"
rm -f "$prefix"-[0-9]*.png

# One snapshot at a time on this machine: several contributors may be taking
# snapshots concurrently, and overlapping app instances disturb each other.
lock="${TMPDIR:-/tmp}/cupo-snapshot.lock"
waited=0
until mkdir "$lock" 2>/dev/null; do
  holder="$(cat "$lock/pid" 2>/dev/null || true)"
  if [[ -n "$holder" ]] && ! kill -0 "$holder" 2>/dev/null; then
    rm -rf "$lock"          # the holder is gone; its lock is stale
    continue
  fi
  if [[ $waited -ge 180 ]]; then
    echo "error: another snapshot has been running for three minutes; try again later" >&2
    exit 1
  fi
  sleep 2
  waited=$((waited + 2))
done
echo $$ > "$lock/pid"
release_lock() { rm -rf "$lock"; }

# The app runs in background mode unless CUPO_SNAPSHOT_FOREGROUND=1: it never takes the keyboard focus from the person
# at the Mac, and its windows stay behind other applications'. The capture is the same either way.
background_argument=()
if [[ "${CUPO_SNAPSHOT_FOREGROUND:-0}" != "1" ]]; then
  background_argument=(--background)
fi
"$app" "$@" ${background_argument[@]+"${background_argument[@]}"} >"$prefix.stdout.log" 2>"$prefix.stderr.log" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; release_lock' EXIT

sleep "${CUPO_SNAPSHOT_DELAY:-5}"
if ! kill -0 "$pid" 2>/dev/null; then
  echo "error: Cupo exited before the snapshot; last lines of $prefix.stderr.log:" >&2
  tail -n 20 "$prefix.stderr.log" >&2 || true
  exit 1
fi

index=0
while read -r id layer size title; do
  [[ -n "$id" ]] || continue
  index=$((index + 1))
  screencapture -x -o -l "$id" "$prefix-$index.png"
  echo "$prefix-$index.png  (${size}, layer $layer${title:+, \"$title\"})"
done < <("$tool" "$pid")

if [[ $index -eq 0 ]]; then
  echo "error: Cupo is running but has no on-screen window" >&2
  exit 1
fi
