#!/usr/bin/env bash
# Cupo Hyprland Installer — First-Class Omarchy & CachyOS Support
#
# Non-interactive, idempotent, atomic installer for Cupo's Linux desktop entry,
# icons, Wayland launcher, systemd user unit, Hyprland window rules, and Omarchy
# / Waybar integration. Never clobbers existing user configs; creates timestamped
# backups before modifying any existing file.
#
# Usage:
#   install-hyprland.sh [OPTIONS]
#
# Options:
#   --omarchy       Force Omarchy integration mode (auto-detected by default)
#   --cachyos       Force CachyOS integration mode (auto-detected by default)
#   --hyprland      Generic Hyprland mode (skip Omarchy-specific wiring)
#   --prefix DIR    Install prefix for launcher/icons/desktop (default: ~/.local)
#   --check-only    Run environment & prerequisite checks without writing files
#   --uninstall     Cleanly remove Cupo-managed files and include directives
#   --no-systemd    Do not install or enable the systemd --user cupo.service
#   -h, --help      Show this help message

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGING_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ICONS_DIR="$PACKAGING_ROOT/icons"

XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-${HOME}/.config}"
XDG_DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"

MODE="auto"
PREFIX="${HOME}/.local"
CHECK_ONLY=0
UNINSTALL=0
ENABLE_SYSTEMD=1

MARKER_BEGIN="# >>> cupo-managed (do not edit between markers) >>>"
MARKER_END="# <<< cupo-managed <<<"
CSS_MARKER_BEGIN="/* >>> cupo-managed (do not edit between markers) >>> */"
CSS_MARKER_END="/* <<< cupo-managed <<< */"

usage() {
  sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

log_info() {
  printf '[cupo] %s\n' "$*"
}

log_ok() {
  printf '[ OK ] %s\n' "$*"
}

log_warn() {
  printf '[WARN] %s\n' "$*" >&2
}

log_err() {
  printf '[FAIL] %s\n' "$*" >&2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --omarchy)
      MODE="omarchy"
      shift
      ;;
    --cachyos)
      MODE="cachyos"
      shift
      ;;
    --hyprland)
      MODE="hyprland"
      shift
      ;;
    --prefix)
      if [[ $# -lt 2 ]]; then
        log_err "--prefix requires a directory argument"
        exit 2
      fi
      PREFIX="$2"
      shift 2
      ;;
    --check-only)
      CHECK_ONLY=1
      shift
      ;;
    --uninstall)
      UNINSTALL=1
      shift
      ;;
    --no-systemd)
      ENABLE_SYSTEMD=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      log_err "Unknown option: $1"
      usage >&2
      exit 2
      ;;
  esac
done

# ------------------------------------------------------------------------------
# Distro & Environment Auto-Detection
# ------------------------------------------------------------------------------
DETECTED_OMARCHY=0
DETECTED_CACHYOS=0
DETECTED_ARCH=0
DETECTED_HYPRLAND=0
DETECTED_WAYBAR=0
DETECTED_NVIDIA=0
DETECTED_SECRET_SERVICE=0

if [[ -d "${XDG_DATA_HOME}/omarchy" || -d "${XDG_CONFIG_HOME}/omarchy" ]]; then
  DETECTED_OMARCHY=1
fi

if [[ -r /etc/os-release ]]; then
  if grep -qiE '^ID=cachyos|NAME=.*CachyOS' /etc/os-release; then
    DETECTED_CACHYOS=1
  fi
  if grep -qiE '^ID=arch|^ID_LIKE=.*arch' /etc/os-release; then
    DETECTED_ARCH=1
  fi
fi

if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] || command -v hyprctl >/dev/null 2>&1 || [[ -d "${XDG_CONFIG_HOME}/hypr" ]]; then
  DETECTED_HYPRLAND=1
fi

if command -v waybar >/dev/null 2>&1 || [[ -d "${XDG_CONFIG_HOME}/waybar" ]]; then
  DETECTED_WAYBAR=1
fi

if [[ -r /proc/driver/nvidia/version || -d /sys/module/nvidia_drm || -e /dev/nvidia0 ]]; then
  DETECTED_NVIDIA=1
fi

if command -v gnome-keyring-daemon >/dev/null 2>&1 || \
   command -v kwalletd6 >/dev/null 2>&1 || \
   command -v keepassxc >/dev/null 2>&1 || \
   command -v secret-tool >/dev/null 2>&1; then
  DETECTED_SECRET_SERVICE=1
fi

if [[ "$MODE" == "auto" ]]; then
  if [[ "$DETECTED_OMARCHY" -eq 1 ]]; then
    MODE="omarchy"
  elif [[ "$DETECTED_CACHYOS" -eq 1 ]]; then
    MODE="cachyos"
  else
    MODE="hyprland"
  fi
fi

# ------------------------------------------------------------------------------
# Atomic File Helpers (backup-first, temp-file + mv)
# ------------------------------------------------------------------------------
backup_if_exists() {
  local target="$1"
  if [[ -f "$target" ]]; then
    local stamp
    stamp="$(date +%Y%m%d%H%M%S)"
    cp -p "$target" "${target}.cupo-bak.${stamp}"
  fi
}

atomic_install_file() {
  local src="$1"
  local dest="$2"
  local perms="$3"
  local dest_dir
  dest_dir="$(dirname "$dest")"
  mkdir -p "$dest_dir"

  # Skip if destination already matches source byte-for-byte (idempotent).
  if [[ -f "$dest" ]] && cmp -s "$src" "$dest"; then
    chmod "$perms" "$dest"
    return 0
  fi

  local tmp_file
  tmp_file="$(mktemp "${dest_dir}/.cupo-tmp.XXXXXX")"
  cp "$src" "$tmp_file"
  chmod "$perms" "$tmp_file"
  mv -f "$tmp_file" "$dest"
}

ensure_managed_block() {
  local target="$1"
  local block_body="$2"
  local target_dir
  target_dir="$(dirname "$target")"
  mkdir -p "$target_dir"

  local desired
  desired="$(printf '%s\n%s\n%s\n' "$MARKER_BEGIN" "$block_body" "$MARKER_END")"

  if [[ -f "$target" ]] && grep -Fq "$MARKER_BEGIN" "$target"; then
    # Replace existing managed block idempotently.
    local tmp_file
    tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
    awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" -v body="$block_body" '
      $0 == begin {
        print begin
        print body
        print end
        in_block = 1
        next
      }
      $0 == end {
        in_block = 0
        next
      }
      !in_block { print }
    ' "$target" > "$tmp_file"
    if ! cmp -s "$target" "$tmp_file"; then
      backup_if_exists "$target"
      mv -f "$tmp_file" "$target"
    else
      rm -f "$tmp_file"
    fi
  else
    if [[ -f "$target" ]]; then
      backup_if_exists "$target"
    fi
    local tmp_file
    tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
    if [[ -f "$target" ]]; then
      cat "$target" > "$tmp_file"
      printf '\n' >> "$tmp_file"
    fi
    printf '%s' "$desired" >> "$tmp_file"
    mv -f "$tmp_file" "$target"
  fi
}

remove_managed_block() {
  local target="$1"
  if [[ ! -f "$target" ]] || ! grep -Fq "$MARKER_BEGIN" "$target"; then
    return 0
  fi
  local target_dir
  target_dir="$(dirname "$target")"
  local tmp_file
  tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
  awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" '
    $0 == begin { in_block = 1; next }
    $0 == end   { in_block = 0; next }
    !in_block   { print }
  ' "$target" > "$tmp_file"
  backup_if_exists "$target"
  mv -f "$tmp_file" "$target"
}

ensure_css_import() {
  local target="$1"
  local import_line="$2"
  local target_dir
  target_dir="$(dirname "$target")"
  mkdir -p "$target_dir"

  if [[ -f "$target" ]] && grep -Fq "$CSS_MARKER_BEGIN" "$target"; then
    local tmp_file
    tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
    awk -v begin="$CSS_MARKER_BEGIN" -v end="$CSS_MARKER_END" -v body="$import_line" '
      $0 == begin {
        print begin
        print body
        print end
        in_block = 1
        next
      }
      $0 == end {
        in_block = 0
        next
      }
      !in_block { print }
    ' "$target" > "$tmp_file"
    if ! cmp -s "$target" "$tmp_file"; then
      backup_if_exists "$target"
      mv -f "$tmp_file" "$target"
    else
      rm -f "$tmp_file"
    fi
    return 0
  fi

  # Place @import immediately after the last existing @import line so GTK CSS
  # accepts it without rule-ordering warnings and Omarchy theme colors load first.
  local tmp_file
  tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
  if [[ -f "$target" ]]; then
    local last_import
    last_import="$(awk '/^[[:space:]]*@import[[:space:]]/ { last = NR } END { print last + 0 }' "$target")"
    if [[ "$last_import" -gt 0 ]]; then
      awk -v line="$last_import" -v begin="$CSS_MARKER_BEGIN" -v end="$CSS_MARKER_END" -v body="$import_line" '
        { print }
        NR == line {
          print begin
          print body
          print end
        }
      ' "$target" > "$tmp_file"
    else
      {
        printf '%s\n%s\n%s\n\n' "$CSS_MARKER_BEGIN" "$import_line" "$CSS_MARKER_END"
        cat "$target"
      } > "$tmp_file"
    fi
    backup_if_exists "$target"
  else
    printf '%s\n%s\n%s\n' "$CSS_MARKER_BEGIN" "$import_line" "$CSS_MARKER_END" > "$tmp_file"
  fi
  mv -f "$tmp_file" "$target"
}

remove_css_import() {
  local target="$1"
  if [[ ! -f "$target" ]] || ! grep -Fq "$CSS_MARKER_BEGIN" "$target"; then
    return 0
  fi
  local target_dir
  target_dir="$(dirname "$target")"
  local tmp_file
  tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
  awk -v begin="$CSS_MARKER_BEGIN" -v end="$CSS_MARKER_END" '
    $0 == begin { in_block = 1; next }
    $0 == end   { in_block = 0; next }
    !in_block   { print }
  ' "$target" > "$tmp_file"
  backup_if_exists "$target"
  mv -f "$tmp_file" "$target"
}

# ------------------------------------------------------------------------------
# Environment Diagnostic Summary (--check-only and normal runs)
# ------------------------------------------------------------------------------
run_environment_check() {
  log_info "Detected profile: mode=${MODE} (omarchy=${DETECTED_OMARCHY} cachyos=${DETECTED_CACHYOS} arch=${DETECTED_ARCH})"
  log_info "Desktop stack:    hyprland=${DETECTED_HYPRLAND} waybar=${DETECTED_WAYBAR} nvidia=${DETECTED_NVIDIA} secret-service=${DETECTED_SECRET_SERVICE}"

  if [[ "$DETECTED_HYPRLAND" -eq 1 ]]; then
    log_ok "Hyprland environment detected"
  else
    log_warn "Hyprland not detected in PATH or ~/.config/hypr (configs can still be installed)"
  fi

  if [[ "$DETECTED_WAYBAR" -eq 1 ]]; then
    log_ok "Waybar detected"
  else
    log_warn "Waybar not detected (install waybar for the custom/cupo status bar module)"
  fi

  if [[ "$DETECTED_NVIDIA" -eq 1 ]]; then
    log_ok "NVIDIA GPU detected — cupo-wayland.sh will apply WEBKIT_DISABLE_DMABUF_RENDERER=1 automatically"
  fi

  if [[ "$DETECTED_SECRET_SERVICE" -eq 1 ]]; then
    log_ok "Secret Service provider detected for API-key providers"
  else
    log_warn "No Secret Service daemon detected (install gnome-keyring or kwallet for API-key providers)"
  fi

  if command -v cupo-probe >/dev/null 2>&1; then
    log_ok "cupo-probe found at $(command -v cupo-probe)"
  else
    log_warn "cupo-probe not yet in PATH (build via PKGBUILD or cargo build --release)"
  fi

  if [[ -x "/usr/lib/cupo/cupo-bin" || -x "${PREFIX}/lib/cupo/cupo-bin" ]]; then
    log_ok "cupo-bin found"
  else
    log_warn "cupo-bin not yet installed in /usr/lib/cupo/cupo-bin or ${PREFIX}/lib/cupo/cupo-bin"
  fi
}

# ------------------------------------------------------------------------------
# Uninstall Flow
# ------------------------------------------------------------------------------
run_uninstall() {
  log_info "Uninstalling Cupo Hyprland integration (prefix=${PREFIX})..."

  if command -v systemctl >/dev/null 2>&1 && systemctl --user is-enabled cupo.service >/dev/null 2>&1; then
    systemctl --user disable --now cupo.service >/dev/null 2>&1 || true
    log_ok "Disabled systemd user service cupo.service"
  fi

  rm -f "${XDG_CONFIG_HOME}/systemd/user/cupo.service"
  rm -f "${PREFIX}/bin/cupo"
  rm -f "${PREFIX}/share/applications/net.fnxlabs.cupo.desktop"
  rm -f "${XDG_CONFIG_HOME}/hypr/conf.d/cupo.conf"
  rm -f "${XDG_CONFIG_HOME}/hypr/conf.d/cupo-omarchy-autostart.conf"
  rm -f "${XDG_CONFIG_HOME}/hypr/conf.d/cupo-omarchy-bindings.conf"
  rm -f "${XDG_CONFIG_HOME}/waybar/cupo.css"
  rm -f "${XDG_CONFIG_HOME}/waybar/cupo-module.jsonc"

  local sz
  for sz in 16 32 48 64 128 256 512; do
    rm -f "${PREFIX}/share/icons/hicolor/${sz}x${sz}/apps/net.fnxlabs.cupo.png"
  done
  rm -f "${PREFIX}/share/icons/hicolor/scalable/apps/net.fnxlabs.cupo.svg"
  rm -f "${PREFIX}/share/icons/hicolor/scalable/apps/net.fnxlabs.cupo-symbolic.svg"

  remove_managed_block "${XDG_CONFIG_HOME}/hypr/hyprland.conf"
  remove_managed_block "${XDG_CONFIG_HOME}/hypr/autostart.conf"
  remove_managed_block "${XDG_CONFIG_HOME}/hypr/bindings.conf"
  remove_css_import "${XDG_CONFIG_HOME}/waybar/style.css"

  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload >/dev/null 2>&1 || true
  fi

  log_ok "Cupo Hyprland integration uninstalled cleanly (your Cupo data in ${XDG_DATA_HOME}/cupo was preserved)."
}

# ------------------------------------------------------------------------------
# Main Install Flow
# ------------------------------------------------------------------------------
run_install() {
  run_environment_check

  if [[ "$CHECK_ONLY" -eq 1 ]]; then
    log_ok "Check-only mode complete; no files were modified."
    exit 0
  fi

  log_info "Installing Cupo (${MODE} profile) into prefix=${PREFIX}..."

  # 1. Wayland/Hyprland smart launcher
  atomic_install_file "$SCRIPT_DIR/launcher/cupo-wayland.sh" "${PREFIX}/bin/cupo" 0755
  log_ok "Installed smart Wayland launcher -> ${PREFIX}/bin/cupo"

  # 2. XDG desktop entry & hicolor icons
  atomic_install_file "$SCRIPT_DIR/xdg/net.fnxlabs.cupo.desktop" \
    "${PREFIX}/share/applications/net.fnxlabs.cupo.desktop" 0644

  local sz
  for sz in 16 32 48 64 128 256 512; do
    if [[ -f "${ICONS_DIR}/${sz}x${sz}.png" ]]; then
      atomic_install_file "${ICONS_DIR}/${sz}x${sz}.png" \
        "${PREFIX}/share/icons/hicolor/${sz}x${sz}/apps/net.fnxlabs.cupo.png" 0644
    fi
  done
  if [[ -f "${ICONS_DIR}/cupo.svg" ]]; then
    atomic_install_file "${ICONS_DIR}/cupo.svg" \
      "${PREFIX}/share/icons/hicolor/scalable/apps/net.fnxlabs.cupo.svg" 0644
  fi
  if [[ -f "${ICONS_DIR}/cupo-symbolic.svg" ]]; then
    atomic_install_file "${ICONS_DIR}/cupo-symbolic.svg" \
      "${PREFIX}/share/icons/hicolor/scalable/apps/net.fnxlabs.cupo-symbolic.svg" 0644
  fi
  log_ok "Installed desktop entry and hicolor icons"

  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "${PREFIX}/share/applications" >/dev/null 2>&1 || true
  fi
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t "${PREFIX}/share/icons/hicolor" >/dev/null 2>&1 || true
  fi

  # 3. Hyprland window rules drop-in
  local hypr_conf_d="${XDG_CONFIG_HOME}/hypr/conf.d"
  atomic_install_file "$SCRIPT_DIR/hyprland/cupo.conf" "${hypr_conf_d}/cupo.conf" 0644
  if [[ -f "${XDG_CONFIG_HOME}/hypr/hyprland.conf" ]]; then
    ensure_managed_block "${XDG_CONFIG_HOME}/hypr/hyprland.conf" \
      "source = ${hypr_conf_d}/cupo.conf"
  fi
  log_ok "Installed Hyprland window rules -> ${hypr_conf_d}/cupo.conf"

  # 4. Omarchy-first wiring (autostart + bindd cheatsheet + Waybar theme CSS)
  if [[ "$MODE" == "omarchy" ]]; then
    atomic_install_file "$SCRIPT_DIR/omarchy/hypr-autostart.conf" \
      "${hypr_conf_d}/cupo-omarchy-autostart.conf" 0644
    atomic_install_file "$SCRIPT_DIR/omarchy/hypr-bindings.conf" \
      "${hypr_conf_d}/cupo-omarchy-bindings.conf" 0644

    if [[ -f "${XDG_CONFIG_HOME}/hypr/autostart.conf" ]]; then
      ensure_managed_block "${XDG_CONFIG_HOME}/hypr/autostart.conf" \
        "source = ${hypr_conf_d}/cupo-omarchy-autostart.conf"
    fi
    if [[ -f "${XDG_CONFIG_HOME}/hypr/bindings.conf" ]]; then
      ensure_managed_block "${XDG_CONFIG_HOME}/hypr/bindings.conf" \
        "source = ${hypr_conf_d}/cupo-omarchy-bindings.conf"
    fi
    log_ok "Wired Omarchy autostart and SUPER+K bindd keybindings"
  fi

  # 5. Waybar drop-in module reference & dynamic stylesheet
  if [[ "$DETECTED_WAYBAR" -eq 1 || "$MODE" == "omarchy" || "$MODE" == "cachyos" ]]; then
    local waybar_dir="${XDG_CONFIG_HOME}/waybar"
    atomic_install_file "$SCRIPT_DIR/omarchy/waybar-module.jsonc" \
      "${waybar_dir}/cupo-module.jsonc" 0644
    atomic_install_file "$SCRIPT_DIR/omarchy/waybar-style.css" \
      "${waybar_dir}/cupo.css" 0644
    if [[ -f "${waybar_dir}/style.css" ]]; then
      ensure_css_import "${waybar_dir}/style.css" '@import "cupo.css";'
    fi
    log_ok "Installed Waybar module snippet and theme-synced cupo.css -> ${waybar_dir}"
  fi

  # 6. Hardened systemd --user service (skip auto-enabling when Omarchy autostart handles --tray)
  if [[ "$ENABLE_SYSTEMD" -eq 1 ]]; then
    local svc_dest="${XDG_CONFIG_HOME}/systemd/user/cupo.service"
    local svc_tmp
    mkdir -p "$(dirname "$svc_dest")"
    svc_tmp="$(mktemp "$(dirname "$svc_dest")/.cupo-svc.XXXXXX")"
    sed "s|^ExecStart=/usr/bin/cupo|ExecStart=${PREFIX}/bin/cupo|" \
      "$SCRIPT_DIR/systemd/cupo.service" > "$svc_tmp"
    atomic_install_file "$svc_tmp" "$svc_dest" 0644
    rm -f "$svc_tmp"
    if command -v systemctl >/dev/null 2>&1; then
      systemctl --user daemon-reload >/dev/null 2>&1 || true
      if [[ "$MODE" != "omarchy" ]]; then
        log_info "To start Cupo automatically with systemd, run: systemctl --user enable --now cupo.service"
      else
        log_info "Omarchy autostart handles 'cupo --tray'; cupo.service is also installed if you prefer systemd."
      fi
    fi
    log_ok "Installed systemd user unit -> ${svc_dest}"
  fi

  # 7. Verification checklist
  printf '\n'
  log_info "=== Cupo Hyprland Verification Checklist ==="
  printf '  1. Add "custom/cupo" to modules-right in %s/waybar/config.jsonc\n' "$XDG_CONFIG_HOME"
  printf '     (snippet saved at %s/waybar/cupo-module.jsonc)\n' "$XDG_CONFIG_HOME"
  printf '  2. Reload Hyprland:  hyprctl reload\n'
  printf '  3. Test Waybar JSON: cupo-probe --demo --waybar\n'
  printf '  4. Test GUI demo:    cupo --demo\n'
  printf '  5. Toggle popover:   SUPER + SHIFT + U\n'
  if [[ "$MODE" == "omarchy" ]]; then
    printf '  6. Confirm keybind:  press SUPER + K to verify "Cupo AI Quota" appears\n'
  fi
  printf '\n'
}

if [[ "$UNINSTALL" -eq 1 ]]; then
  run_uninstall
else
  run_install
fi
