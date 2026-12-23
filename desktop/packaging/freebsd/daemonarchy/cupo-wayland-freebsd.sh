#!/bin/sh
# Cupo Wayland / Hyprland POSIX Smart Launcher for FreeBSD & Daemonarchy
# Installed as: /usr/local/bin/cupo (invoking /usr/local/libexec/cupo/cupo-bin)
#
# Strict POSIX /bin/sh (zero bashisms, zero systemd). Ensures native Wayland
# rendering and prevents WebKitGTK DMA-BUF blank/flickering windows on Hyprland.

set -eu

SELF_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"

find_cupo_bin() {
  for cand in \
    "${CUPO_BIN:-}" \
    "/usr/local/libexec/cupo/cupo-bin" \
    "/usr/local/lib/cupo/cupo-bin" \
    "${HOME}/.local/libexec/cupo/cupo-bin" \
    "${HOME}/.local/lib/cupo/cupo-bin" \
    "${SELF_DIR}/../libexec/cupo/cupo-bin" \
    "${SELF_DIR}/../lib/cupo/cupo-bin" \
    "${SELF_DIR}/cupo-bin"
  do
    if [ -n "$cand" ] && [ -x "$cand" ] && [ ! -d "$cand" ]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  return 1
}

export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-${HOME}/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-${HOME}/.cache}"

if [ -n "${CUPO_DATA_DIR:-}" ]; then
  export CUPO_DATA_DIR
fi

IS_WAYLAND=0
IS_HYPRLAND=0
IS_NVIDIA=0

if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ] || [ "${XDG_SESSION_TYPE:-}" = "wayland" ]; then
  IS_WAYLAND=1
fi
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
  IS_HYPRLAND=1
fi
if [ -e /dev/nvidia0 ] || [ "${__GLX_VENDOR_LIBRARY_NAME:-}" = "nvidia" ]; then
  IS_NVIDIA=1
fi

if [ "$IS_WAYLAND" -eq 1 ]; then
  export GDK_BACKEND="${GDK_BACKEND:-wayland}"
fi

if [ "${CUPO_WEBKIT_DMABUF:-0}" != "1" ]; then
  if [ "$IS_NVIDIA" -eq 1 ] || [ "$IS_HYPRLAND" -eq 1 ] || [ "$IS_WAYLAND" -eq 1 ]; then
    export WEBKIT_DISABLE_DMABUF_RENDERER="${WEBKIT_DISABLE_DMABUF_RENDERER:-1}"
  fi
fi

if [ "${1:-}" = "--print-wayland-env" ]; then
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
  printf 'cupo: error: could not locate cupo-bin (expected /usr/local/libexec/cupo/cupo-bin or $CUPO_BIN)\n' >&2
  exit 127
fi

exec "$RESOLVED_BIN" "$@"
