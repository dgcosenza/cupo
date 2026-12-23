#!/bin/sh
# Cupo Installer for FreeBSD & Daemonarchy (Hyprland + Waybar, zero systemd)
#
# Strict POSIX /bin/sh (FreeBSD base does not ship bash by default).
# Supports both headless CLI/Waybar setups (--cli-only) and full Daemonarchy
# Tauri v2 GUI + Hyprland + Waybar + XDG autostart installation.
#
# Usage:
#   install-freebsd.sh [OPTIONS]
#
# Options:
#   --cli-only      Build & install cupo-probe CLI only (headless FreeBSD / jails / Waybar)
#   --install-deps  Install build & runtime dependencies via FreeBSD pkg (requires root/doas/sudo)
#   --no-build      Skip cargo/npm build and install existing binaries & desktop configs only
#   --prefix DIR    Install prefix (default: /usr/local when root, ~/.local otherwise)
#   --check-only    Run FreeBSD/Daemonarchy environment checks without modifying files
#   --uninstall     Cleanly remove Cupo-managed binaries, desktop entry, and config includes
#   -h, --help      Show this help message

set -eu

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
PACKAGING_ROOT="$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)"
DESKTOP_ROOT="$(CDPATH='' cd -- "${PACKAGING_ROOT}/.." && pwd)"
ICONS_DIR="${PACKAGING_ROOT}/icons"
DAEMONARCHY_DIR="${SCRIPT_DIR}/daemonarchy"

XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-${HOME}/.config}"
XDG_DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"

CLI_ONLY=0
INSTALL_DEPS=0
NO_BUILD=0
CHECK_ONLY=0
UNINSTALL=0

if [ "$(id -u)" -eq 0 ]; then
  PREFIX="/usr/local"
else
  PREFIX="${HOME}/.local"
fi

MARKER_BEGIN="# >>> cupo-managed (do not edit between markers) >>>"
MARKER_END="# <<< cupo-managed <<<"
CSS_MARKER_BEGIN="/* >>> cupo-managed (do not edit between markers) >>> */"
CSS_MARKER_END="/* <<< cupo-managed <<< */"

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

log_info() {
  printf '[cupo-freebsd] %s\n' "$*"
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

while [ "$#" -gt 0 ]; do
  case "$1" in
    --cli-only)
      CLI_ONLY=1
      shift
      ;;
    --install-deps)
      INSTALL_DEPS=1
      shift
      ;;
    --no-build)
      NO_BUILD=1
      shift
      ;;
    --prefix)
      if [ "$#" -lt 2 ]; then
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

DETECTED_FREEBSD=0
DETECTED_DAEMONARCHY=0
DETECTED_HYPRLAND=0
DETECTED_WAYBAR=0

if [ "$(uname -s)" = "FreeBSD" ]; then
  DETECTED_FREEBSD=1
fi
if [ -d "${XDG_CONFIG_HOME}/daemonarchy" ] || [ -d "${XDG_DATA_HOME}/daemonarchy" ] || [ -d "${XDG_CONFIG_HOME}/omarchy" ]; then
  DETECTED_DAEMONARCHY=1
fi
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] || command -v hyprctl >/dev/null 2>&1 || [ -d "${XDG_CONFIG_HOME}/hypr" ]; then
  DETECTED_HYPRLAND=1
fi
if command -v waybar >/dev/null 2>&1 || [ -d "${XDG_CONFIG_HOME}/waybar" ]; then
  DETECTED_WAYBAR=1
fi

backup_if_exists() {
  target_file="$1"
  if [ -f "$target_file" ]; then
    stamp="$(date +%Y%m%d%H%M%S)"
    cp -p "$target_file" "${target_file}.cupo-bak.${stamp}"
  fi
}

atomic_install_file() {
  src_file="$1"
  dest_file="$2"
  perms="$3"
  dest_dir="$(dirname -- "$dest_file")"
  mkdir -p "$dest_dir"

  if [ -f "$dest_file" ] && cmp -s "$src_file" "$dest_file"; then
    chmod "$perms" "$dest_file"
    return 0
  fi

  tmp_file="$(mktemp "${dest_dir}/.cupo-tmp.XXXXXX")"
  cp "$src_file" "$tmp_file"
  chmod "$perms" "$tmp_file"
  mv -f "$tmp_file" "$dest_file"
}

ensure_managed_block() {
  target_file="$1"
  block_body="$2"
  target_dir="$(dirname -- "$target_file")"
  mkdir -p "$target_dir"

  if [ -f "$target_file" ] && grep -Fq "$MARKER_BEGIN" "$target_file"; then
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
    ' "$target_file" > "$tmp_file"
    if ! cmp -s "$target_file" "$tmp_file"; then
      backup_if_exists "$target_file"
      mv -f "$tmp_file" "$target_file"
    else
      rm -f "$tmp_file"
    fi
  else
    if [ -f "$target_file" ]; then
      backup_if_exists "$target_file"
    fi
    tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
    if [ -f "$target_file" ]; then
      cat "$target_file" > "$tmp_file"
      printf '\n' >> "$tmp_file"
    fi
    printf '%s\n%s\n%s\n' "$MARKER_BEGIN" "$block_body" "$MARKER_END" >> "$tmp_file"
    mv -f "$tmp_file" "$target_file"
  fi
}

remove_managed_block() {
  target_file="$1"
  if [ ! -f "$target_file" ] || ! grep -Fq "$MARKER_BEGIN" "$target_file"; then
    return 0
  fi
  target_dir="$(dirname -- "$target_file")"
  tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
  awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" '
    $0 == begin { in_block = 1; next }
    $0 == end   { in_block = 0; next }
    !in_block   { print }
  ' "$target_file" > "$tmp_file"
  backup_if_exists "$target_file"
  mv -f "$tmp_file" "$target_file"
}

ensure_css_import() {
  target_file="$1"
  import_line="$2"
  target_dir="$(dirname -- "$target_file")"
  mkdir -p "$target_dir"

  if [ -f "$target_file" ] && grep -Fq "$CSS_MARKER_BEGIN" "$target_file"; then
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
    ' "$target_file" > "$tmp_file"
    if ! cmp -s "$target_file" "$tmp_file"; then
      backup_if_exists "$target_file"
      mv -f "$tmp_file" "$target_file"
    else
      rm -f "$tmp_file"
    fi
    return 0
  fi

  tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
  if [ -f "$target_file" ]; then
    last_import="$(awk '/^[[:space:]]*@import[[:space:]]/ { last = NR } END { print last + 0 }' "$target_file")"
    if [ "$last_import" -gt 0 ]; then
      awk -v line="$last_import" -v begin="$CSS_MARKER_BEGIN" -v end="$CSS_MARKER_END" -v body="$import_line" '
        { print }
        NR == line {
          print begin
          print body
          print end
        }
      ' "$target_file" > "$tmp_file"
    else
      {
        printf '%s\n%s\n%s\n\n' "$CSS_MARKER_BEGIN" "$import_line" "$CSS_MARKER_END"
        cat "$target_file"
      } > "$tmp_file"
    fi
    backup_if_exists "$target_file"
  else
    printf '%s\n%s\n%s\n' "$CSS_MARKER_BEGIN" "$import_line" "$CSS_MARKER_END" > "$tmp_file"
  fi
  mv -f "$tmp_file" "$target_file"
}

remove_css_import() {
  target_file="$1"
  if [ ! -f "$target_file" ] || ! grep -Fq "$CSS_MARKER_BEGIN" "$target_file"; then
    return 0
  fi
  target_dir="$(dirname -- "$target_file")"
  tmp_file="$(mktemp "${target_dir}/.cupo-tmp.XXXXXX")"
  awk -v begin="$CSS_MARKER_BEGIN" -v end="$CSS_MARKER_END" '
    $0 == begin { in_block = 1; next }
    $0 == end   { in_block = 0; next }
    !in_block   { print }
  ' "$target_file" > "$tmp_file"
  backup_if_exists "$target_file"
  mv -f "$tmp_file" "$target_file"
}

install_pkg_deps() {
  if ! command -v pkg >/dev/null 2>&1; then
    log_err "FreeBSD pkg command not found"
    exit 1
  fi
  if [ "$CLI_ONLY" -eq 1 ]; then
    pkgs="rust pkgconf sqlite3"
  else
    pkgs="rust node npm pkgconf gtk3 webkit2-gtk_41 libayatana-appindicator libsecret sqlite3 hicolor-icon-theme xdg-utils"
  fi
  log_info "Installing FreeBSD packages via pkg: ${pkgs}"
  if [ "$(id -u)" -eq 0 ]; then
    # shellcheck disable=SC2086
    pkg install -y $pkgs
  elif command -v doas >/dev/null 2>&1; then
    # shellcheck disable=SC2086
    doas pkg install -y $pkgs
  elif command -v sudo >/dev/null 2>&1; then
    # shellcheck disable=SC2086
    sudo pkg install -y $pkgs
  else
    log_err "Run as root (or install doas/sudo) to use --install-deps"
    exit 1
  fi
}

run_environment_check() {
  log_info "Environment: freebsd=${DETECTED_FREEBSD} daemonarchy=${DETECTED_DAEMONARCHY} hyprland=${DETECTED_HYPRLAND} waybar=${DETECTED_WAYBAR} cli_only=${CLI_ONLY}"
  log_info "Target prefix: ${PREFIX}"

  if command -v cargo >/dev/null 2>&1; then
    log_ok "cargo found: $(command -v cargo)"
  else
    log_warn "cargo not found (install via 'pkg install rust')"
  fi

  if [ "$CLI_ONLY" -eq 0 ]; then
    if command -v npm >/dev/null 2>&1; then
      log_ok "npm found: $(command -v npm)"
    else
      log_warn "npm not found (install via 'pkg install node npm')"
    fi
    if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists webkit2gtk-4.1 2>/dev/null; then
      log_ok "webkit2gtk-4.1 detected via pkg-config"
    else
      log_warn "webkit2gtk-4.1 not detected (install via 'pkg install webkit2-gtk_41 gtk3 libayatana-appindicator')"
    fi
  fi
}

run_uninstall() {
  log_info "Uninstalling Cupo from FreeBSD prefix=${PREFIX}..."
  rm -f "${PREFIX}/bin/cupo-probe"
  rm -f "${PREFIX}/bin/cupo"
  rm -f "${PREFIX}/libexec/cupo/cupo-bin"
  rm -f "${PREFIX}/share/applications/net.fnxlabs.cupo.desktop"
  rm -f "${XDG_CONFIG_HOME}/autostart/net.fnxlabs.cupo.desktop"
  rm -f "${XDG_CONFIG_HOME}/hypr/conf.d/cupo.conf"
  rm -f "${XDG_CONFIG_HOME}/waybar/cupo-module.jsonc"
  rm -f "${XDG_CONFIG_HOME}/waybar/cupo.css"

  for sz in 16 24 32 48 64 128 256 512; do
    rm -f "${PREFIX}/share/icons/hicolor/${sz}x${sz}/apps/net.fnxlabs.cupo.png"
  done
  rm -f "${PREFIX}/share/icons/hicolor/scalable/apps/net.fnxlabs.cupo.svg"
  rm -f "${PREFIX}/share/icons/hicolor/scalable/apps/net.fnxlabs.cupo-symbolic.svg"

  remove_managed_block "${XDG_CONFIG_HOME}/hypr/hyprland.conf"
  remove_css_import "${XDG_CONFIG_HOME}/waybar/style.css"

  log_ok "Cupo uninstalled cleanly (user data in ${XDG_DATA_HOME}/cupo preserved)."
}

run_install() {
  run_environment_check

  if [ "$CHECK_ONLY" -eq 1 ]; then
    log_ok "Check-only mode complete; no files were modified."
    exit 0
  fi

  if [ "$INSTALL_DEPS" -eq 1 ]; then
    install_pkg_deps
  fi

  if [ "$NO_BUILD" -eq 0 ]; then
    if [ "$CLI_ONLY" -eq 1 ]; then
      log_info "Building cupo-probe CLI (pure Rust, no GUI dependencies)..."
      cargo build --release --manifest-path "${DESKTOP_ROOT}/Cargo.toml" -p cupo-cli --bin cupo-probe
    else
      log_info "Building Desktop UI..."
      npm --prefix "${DESKTOP_ROOT}/ui" ci --no-audit --no-fund
      npm --prefix "${DESKTOP_ROOT}/ui" run build
      log_info "Building Cupo desktop + cupo-probe binaries..."
      cargo build --release --manifest-path "${DESKTOP_ROOT}/Cargo.toml" --workspace
    fi
  fi

  PROBE_SRC="${DESKTOP_ROOT}/target/release/cupo-probe"
  if [ -x "$PROBE_SRC" ]; then
    atomic_install_file "$PROBE_SRC" "${PREFIX}/bin/cupo-probe" 0755
    log_ok "Installed cupo-probe -> ${PREFIX}/bin/cupo-probe"
  else
    log_warn "cupo-probe binary not found at ${PROBE_SRC} (skipped binary copy)"
  fi

  if [ "$CLI_ONLY" -eq 1 ]; then
    if [ "$DETECTED_WAYBAR" -eq 1 ] || [ "$DETECTED_DAEMONARCHY" -eq 1 ]; then
      waybar_dir="${XDG_CONFIG_HOME}/waybar"
      atomic_install_file "${DAEMONARCHY_DIR}/waybar-cupo.jsonc" "${waybar_dir}/cupo-module.jsonc" 0644
      atomic_install_file "${DAEMONARCHY_DIR}/waybar-cupo.css" "${waybar_dir}/cupo.css" 0644
      if [ -f "${waybar_dir}/style.css" ]; then
        ensure_css_import "${waybar_dir}/style.css" '@import "cupo.css";'
      fi
      log_ok "Installed Waybar module snippet & CSS -> ${waybar_dir}"
    fi
    log_ok "FreeBSD CLI-only install complete. Test with: ${PREFIX}/bin/cupo-probe --demo --waybar"
    exit 0
  fi

  # Full GUI + Daemonarchy installation
  CUPO_SRC="${DESKTOP_ROOT}/target/release/cupo"
  if [ -x "$CUPO_SRC" ]; then
    atomic_install_file "$CUPO_SRC" "${PREFIX}/libexec/cupo/cupo-bin" 0755
    log_ok "Installed cupo-bin -> ${PREFIX}/libexec/cupo/cupo-bin"
  else
    log_warn "cupo GUI binary not found at ${CUPO_SRC} (skipped binary copy)"
  fi

  atomic_install_file "${DAEMONARCHY_DIR}/cupo-wayland-freebsd.sh" "${PREFIX}/bin/cupo" 0755
  log_ok "Installed POSIX Wayland launcher -> ${PREFIX}/bin/cupo"

  # XDG Desktop Entry (rewrites /usr/local/bin to chosen prefix when non-default)
  desktop_tmp="$(mktemp "${TMPDIR:-/tmp}/cupo-desktop.XXXXXX")"
  sed "s|/usr/local/bin/cupo|${PREFIX}/bin/cupo|g" \
    "${DAEMONARCHY_DIR}/net.fnxlabs.cupo.desktop" > "$desktop_tmp"
  atomic_install_file "$desktop_tmp" "${PREFIX}/share/applications/net.fnxlabs.cupo.desktop" 0644
  rm -f "$desktop_tmp"

  # XDG Autostart entry (zero systemd — works on Daemonarchy/Hyprland & any XDG session)
  autostart_tmp="$(mktemp "${TMPDIR:-/tmp}/cupo-autostart.XXXXXX")"
  cat > "$autostart_tmp" <<EOF
[Desktop Entry]
Type=Application
Version=1.5
Name=Cupo
Comment=Monitor AI coding agent usage limits and reset windows
Exec=${PREFIX}/bin/cupo --tray
Icon=net.fnxlabs.cupo
Terminal=false
Categories=System;Monitor;
StartupWMClass=net.fnxlabs.cupo
X-GNOME-Autostart-enabled=true
Hidden=false
EOF
  atomic_install_file "$autostart_tmp" "${XDG_CONFIG_HOME}/autostart/net.fnxlabs.cupo.desktop" 0644
  rm -f "$autostart_tmp"
  log_ok "Installed XDG autostart entry -> ${XDG_CONFIG_HOME}/autostart/net.fnxlabs.cupo.desktop"

  # Hicolor icons
  for sz in 16 24 32 48 64 128 256 512; do
    if [ -f "${ICONS_DIR}/${sz}x${sz}.png" ]; then
      atomic_install_file "${ICONS_DIR}/${sz}x${sz}.png" \
        "${PREFIX}/share/icons/hicolor/${sz}x${sz}/apps/net.fnxlabs.cupo.png" 0644
    fi
  done
  if [ -f "${ICONS_DIR}/cupo.svg" ]; then
    atomic_install_file "${ICONS_DIR}/cupo.svg" \
      "${PREFIX}/share/icons/hicolor/scalable/apps/net.fnxlabs.cupo.svg" 0644
  fi
  if [ -f "${ICONS_DIR}/cupo-symbolic.svg" ]; then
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

  # Daemonarchy / Hyprland config drop-in
  hypr_conf_d="${XDG_CONFIG_HOME}/hypr/conf.d"
  hypr_tmp="$(mktemp "${TMPDIR:-/tmp}/cupo-hypr.XXXXXX")"
  sed "s|/usr/local/bin/cupo|${PREFIX}/bin/cupo|g" \
    "${DAEMONARCHY_DIR}/hyprland-cupo.conf" > "$hypr_tmp"
  atomic_install_file "$hypr_tmp" "${hypr_conf_d}/cupo.conf" 0644
  rm -f "$hypr_tmp"
  if [ -f "${XDG_CONFIG_HOME}/hypr/hyprland.conf" ]; then
    ensure_managed_block "${XDG_CONFIG_HOME}/hypr/hyprland.conf" \
      "source = ${hypr_conf_d}/cupo.conf"
  fi
  log_ok "Installed Daemonarchy Hyprland rules -> ${hypr_conf_d}/cupo.conf"

  # Waybar config & CSS drop-in
  waybar_dir="${XDG_CONFIG_HOME}/waybar"
  wb_tmp="$(mktemp "${TMPDIR:-/tmp}/cupo-waybar.XXXXXX")"
  sed "s|/usr/local/bin/cupo|${PREFIX}/bin/cupo|g" \
    "${DAEMONARCHY_DIR}/waybar-cupo.jsonc" > "$wb_tmp"
  atomic_install_file "$wb_tmp" "${waybar_dir}/cupo-module.jsonc" 0644
  rm -f "$wb_tmp"
  atomic_install_file "${DAEMONARCHY_DIR}/waybar-cupo.css" "${waybar_dir}/cupo.css" 0644
  if [ -f "${waybar_dir}/style.css" ]; then
    ensure_css_import "${waybar_dir}/style.css" '@import "cupo.css";'
  fi
  log_ok "Installed Daemonarchy Waybar module & stylesheet -> ${waybar_dir}"

  printf '\n'
  log_info "=== Cupo FreeBSD / Daemonarchy Verification Checklist ==="
  printf '  1. Add "custom/cupo" to modules-right in %s/waybar/config.jsonc\n' "$XDG_CONFIG_HOME"
  printf '     (snippet saved at %s/waybar/cupo-module.jsonc)\n' "$XDG_CONFIG_HOME"
  printf '  2. Reload Hyprland:  hyprctl reload\n'
  printf '  3. Test Waybar JSON: %s/bin/cupo-probe --demo --waybar\n' "$PREFIX"
  printf '  4. Test GUI demo:    %s/bin/cupo --demo\n' "$PREFIX"
  printf '  5. Toggle popover:   SUPER + SHIFT + U\n\n'
}

if [ "$UNINSTALL" -eq 1 ]; then
  run_uninstall
else
  run_install
fi
