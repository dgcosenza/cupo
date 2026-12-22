#!/usr/bin/env bash
# Cupo Wayland / Hyprland Smart Launcher
# Installed as: /usr/bin/cupo (invoking /usr/lib/cupo/cupo-bin)
#
# Certified for Hyprland on Omarchy, CachyOS, and Arch Linux (NVIDIA, AMD, Intel).
# Ensures native Wayland rendering, prevents WebKitGTK DMA-BUF blank/flickering
# windows on Hyprland, preserves XDG paths and CUPO_DATA_DIR, and forwards all
# CLI flags verbatim.

set -euo pipefail

resolve_real_path() {
  local target="$1"
  if command -v realpath >/dev/null 2>&1; then
    realpath "$target" 2>/dev/null || printf '%s\n' "$target"
  elif command -v readlink >/dev/null 2>&1; then
    readlink -f "$target" 2>/dev/null || printf '%s\n' "$target"
  else
    printf '%s\n' "$target"
  fi
}

SELF_REAL="$(resolve_real_path "${BASH_SOURCE[0]}")"
SELF_DIR="$(dirname "$SELF_REAL")"

find_cupo_bin() {
  local candidate
  local candidates=()

  if [[ -n "${CUPO_BIN:-}" ]]; then
    candidates+=("$CUPO_BIN")
  fi

  candidates+=(
    "/usr/lib/cupo/cupo-bin"
    "/usr/local/lib/cupo/cupo-bin"
    "${HOME}/.local/lib/cupo/cupo-bin"
    "${SELF_DIR}/../lib/cupo/cupo-bin"
    "${SELF_DIR}/cupo-bin"
  )

  for candidate in "${candidates[@]}"; do
    if [[ -x "$candidate" && ! -d "$candidate" ]]; then
      local cand_real
      cand_real="$(resolve_real_path "$candidate")"
      if [[ "$cand_real" != "$SELF_REAL" ]]; then
        printf '%s\n' "$candidate"
        return 0
      fi
    fi
  done

  return 1
}

detect_nvidia() {
  if [[ -r /proc/driver/nvidia/version ]] || \
     [[ -d /sys/module/nvidia_drm ]] || \
     [[ -e /dev/nvidia0 ]] || \
     [[ "${__GLX_VENDOR_LIBRARY_NAME:-}" == "nvidia" ]]; then
    return 0
  fi
  return 1
}

detect_wayland() {
  if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] || \
     [[ -n "${WAYLAND_DISPLAY:-}" ]] || \
     [[ "${XDG_SESSION_TYPE:-}" == "wayland" ]]; then
    return 0
  fi
  return 1
}

# Preserve caller-supplied XDG directories without clobbering custom paths.
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-${HOME}/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-${HOME}/.cache}"

if [[ -n "${CUPO_DATA_DIR:-}" ]]; then
  export CUPO_DATA_DIR
fi

IS_WAYLAND=0
IS_HYPRLAND=0
IS_NVIDIA=0

if detect_wayland; then
  IS_WAYLAND=1
fi
if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  IS_HYPRLAND=1
fi
if detect_nvidia; then
  IS_NVIDIA=1
fi

# Prefer native Wayland backend on Hyprland / Wayland sessions (avoids blurry XWayland).
if [[ "$IS_WAYLAND" -eq 1 ]]; then
  export GDK_BACKEND="${GDK_BACKEND:-wayland}"
fi

# Prevent blank, white, or flickering WebKitGTK windows under Hyprland and NVIDIA
# Wayland compositors caused by DMA-BUF / explicit-sync renderer mismatches.
# Power users can opt back into DMA-BUF rendering with CUPO_WEBKIT_DMABUF=1.
if [[ "${CUPO_WEBKIT_DMABUF:-0}" == "1" ]]; then
  if [[ "${CUPO_DEBUG_WAYLAND:-0}" == "1" ]]; then
    printf 'cupo-wayland: CUPO_WEBKIT_DMABUF=1 set; leaving WebKitGTK DMA-BUF enabled\n' >&2
  fi
elif [[ "$IS_NVIDIA" -eq 1 || "$IS_HYPRLAND" -eq 1 || "$IS_WAYLAND" -eq 1 ]]; then
  export WEBKIT_DISABLE_DMABUF_RENDERER="${WEBKIT_DISABLE_DMABUF_RENDERER:-1}"
fi

if [[ "${CUPO_DEBUG_WAYLAND:-0}" == "1" ]]; then
  printf 'cupo-wayland: wayland=%d hyprland=%d nvidia=%d GDK_BACKEND=%s WEBKIT_DISABLE_DMABUF_RENDERER=%s\n' \
    "$IS_WAYLAND" \
    "$IS_HYPRLAND" \
    "$IS_NVIDIA" \
    "${GDK_BACKEND:-<unset>}" \
    "${WEBKIT_DISABLE_DMABUF_RENDERER:-<unset>}" >&2
fi

# Diagnostic mode: print resolved Wayland environment without launching the GUI.
if [[ "${1:-}" == "--print-wayland-env" ]]; then
  printf 'IS_WAYLAND=%d\n' "$IS_WAYLAND"
  printf 'IS_HYPRLAND=%d\n' "$IS_HYPRLAND"
  printf 'IS_NVIDIA=%d\n' "$IS_NVIDIA"
  printf 'GDK_BACKEND=%s\n' "${GDK_BACKEND:-}"
  printf 'WEBKIT_DISABLE_DMABUF_RENDERER=%s\n' "${WEBKIT_DISABLE_DMABUF_RENDERER:-}"
  printf 'XDG_DATA_HOME=%s\n' "$XDG_DATA_HOME"
  printf 'XDG_CONFIG_HOME=%s\n' "$XDG_CONFIG_HOME"
  printf 'CUPO_DATA_DIR=%s\n' "${CUPO_DATA_DIR:-}"
  exit 0
fi

if ! RESOLVED_BIN="$(find_cupo_bin)"; then
  printf 'cupo: error: could not locate cupo-bin (expected /usr/lib/cupo/cupo-bin or $CUPO_BIN)\n' >&2
  exit 127
fi

exec "$RESOLVED_BIN" "$@"
