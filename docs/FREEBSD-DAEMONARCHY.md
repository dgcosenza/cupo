# Cupo on FreeBSD & Daemonarchy (Hyprland + Waybar)

Cupo provides first-class support for **FreeBSD 14 / 15 / 16-CURRENT** and **Daemonarchy** (FreeBSD + Hyprland + Waybar desktop inspired by Omarchy), with **zero systemd dependencies**, strict POSIX `/bin/sh` scripts, and full `/usr/local/bin` / FreeBSD Ports conventions.

---

## Architecture & Feature Parity

| Capability | macOS Cupo | FreeBSD & Daemonarchy |
| --- | --- | --- |
| Overview, Agent Detail, Forecast & Charts | SwiftUI native window | Tauri v2 Wayland window (`net.fnxlabs.cupo`) |
| Status Bar / Popover | macOS Menu Bar + Popover | Waybar `"custom/cupo"` (`cupo-probe --waybar`) + StatusNotifier tray + floating `360×540` popover |
| Autostart | `SMAppService` Login Item | XDG Autostart (`~/.config/autostart/net.fnxlabs.cupo.desktop`) + Hyprland `exec-once = /usr/local/bin/cupo --tray` (no `systemd`) |
| Dynamic Theme Sync | macOS System Appearance | Live theme watcher on `~/.config/daemonarchy/current/theme/` and `~/.config/omarchy/current/theme/` |
| Providers (44 total) | Built-in + Declarative | Identical Rust engine (`cupo-core` + `cupo-providers`), `/usr/local/bin` CLI discovery, Gemini OAuth / Antigravity (`agy`) / manual |
| Credential Storage | macOS Keychain | Freedesktop Secret Service (`gnome-keyring` / `kwallet` / `keepassxc`) with non-blocking fast-fail in headless jails |
| Privacy & Data Directory | `~/Library/Application Support/Cupo` (`0700`) | `${XDG_DATA_HOME:-~/.local/share}/cupo` (`0700`, files `0600`) |

---

## 1. Quick Install on FreeBSD / Daemonarchy

### Option A: POSIX Installer (`install-freebsd.sh`)

FreeBSD base ships `/bin/sh` (not bash). The installer is strict POSIX `/bin/sh` and supports both headless CLI/Waybar setups and full Daemonarchy desktops:

```sh
# Headless FreeBSD server / jail / Waybar-only CLI (`cupo-probe` only)
sh desktop/packaging/freebsd/install-freebsd.sh --cli-only

# Full Daemonarchy desktop (installs pkg dependencies, builds UI + GUI + CLI,
# wires Hyprland rules, Waybar module, XDG desktop entry & XDG autostart)
sh desktop/packaging/freebsd/install-freebsd.sh --install-deps

# Dry-run environment check without modifying files
sh desktop/packaging/freebsd/install-freebsd.sh --check-only

# Clean uninstall (preserves quota history in ~/.local/share/cupo)
sh desktop/packaging/freebsd/install-freebsd.sh --uninstall
```

### Option B: FreeBSD Port (`sysutils/cupo`)

An authentic FreeBSD port skeleton lives in [desktop/packaging/freebsd/port/](../desktop/packaging/freebsd/port/):

- `Makefile` (`PORTNAME=cupo`, `CATEGORIES=sysutils`, `USES=cargo pkgconfig`, `OPTIONS_DEFINE=GUI HYPRLAND WAYBAR`)
- `pkg-descr`
- `pkg-plist`

Disable the `GUI` option (`make -C desktop/packaging/freebsd/port OPTIONS_UNSET=GUI install`) to build a pure-Rust CLI-only `cupo-probe` package with zero GTK/WebKitGTK dependencies.

---

## 2. Daemonarchy Hyprland & Waybar Integration

Drop-in configs live in [desktop/packaging/freebsd/daemonarchy/](../desktop/packaging/freebsd/daemonarchy/):

- **`hyprland-cupo.conf`:** `exec-once = /usr/local/bin/cupo --tray`, floating/pinned `360×540` popover rules (`move 100%-376 48`, `rounding 12`, hairline border & blur), and `SUPER + SHIFT + U` / `SUPER + ALT + U` keybindings (plus Hyprland v0.53+ named `windowrule { /* rules */ }` syntax notes).
- **`waybar-cupo.jsonc`:** `"custom/cupo"` module executing `/usr/local/bin/cupo-probe --waybar` every 60s with left-click popover toggle, right-click instant refresh, and middle-click Overview launch.
- **`waybar-cupo.css`:** Dynamic theme stylesheet compatible with `@import "../daemonarchy/current/theme/waybar.css";` and `@import "../omarchy/current/theme/waybar.css";`.
- **`net.fnxlabs.cupo.desktop`:** XDG Desktop Entry pointing to `/usr/local/bin/cupo` (`Categories=System;Monitor;`).
- **`cupo-wayland-freebsd.sh`:** POSIX `/bin/sh` Wayland launcher setting `GDK_BACKEND=wayland` and `WEBKIT_DISABLE_DMABUF_RENDERER=1` on Hyprland/NVIDIA (override with `CUPO_WEBKIT_DMABUF=1`).

---

## 3. Certification & Verification

Run the automated POSIX certification suite (and verify live `cupo-probe` output):

```sh
sh desktop/scripts/certify-freebsd-daemonarchy.sh --require-probe
cupo-probe --hyprland-check
cupo-probe --demo --waybar
```
