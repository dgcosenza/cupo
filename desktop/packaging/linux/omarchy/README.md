# Cupo for Omarchy — 30-Second Setup

This pack wires Cupo natively into **Omarchy** (Hyprland + Waybar + dynamic theme sync + `SUPER + K` keybinding cheatsheet).

## 1. One-Command Install

If you installed the `cupo` package (or built from source), run:

```bash
desktop/packaging/linux/install-hyprland.sh --omarchy
```

To verify your setup without modifying any files first:

```bash
desktop/packaging/linux/install-hyprland.sh --omarchy --check-only
```

## 2. What Gets Configured

| Omarchy Surface | Drop-in File | Behavior |
| --- | --- | --- |
| Hyprland window rules | `~/.config/hypr/conf.d/cupo.conf` | Main window (`920×620` min) + pinned `360×540` popover anchored top-right below Waybar |
| Hyprland autostart | `~/.config/hypr/autostart.conf` (via `source`) | `exec-once = cupo --tray` starts silently without stealing focus |
| Hyprland keybindings | `~/.config/hypr/bindings.conf` (via `source`) | `SUPER + SHIFT + U` toggles Cupo Popover; `SUPER + ALT + U` opens Overview (both shown in `SUPER + K`!) |
| Waybar module | `waybar-module.jsonc` (`"custom/cupo"`) | Runs `cupo-probe --waybar` every 60s; left-click popover, right-click refresh (`RTMIN+12`), middle-click Overview |
| Waybar theme CSS | `~/.config/waybar/cupo.css` | Inherits `@foreground` from `~/.config/omarchy/current/theme/waybar.css` + semantic severity colors |

## 3. Dynamic Theme Sync

Omarchy updates `~/.config/omarchy/current/theme/waybar.css` whenever you switch themes (`omarchy-theme-set` / `SUPER + CTRL + SHIFT + SPACE`).

In `~/.config/waybar/style.css`, keep Omarchy's theme import first, followed by Cupo's module stylesheet:

```css
@import "../omarchy/current/theme/waybar.css";
@import "cupo.css";
```

Cupo automatically follows your active Omarchy foreground and hover contrast while preserving clear emerald / sky / amber / coral quota status indicators.

## 4. Quick Verification

```bash
# Test Waybar JSON output without touching real credentials
cupo-probe --demo --waybar

# Force an immediate Waybar module refresh
pkill -RTMIN+12 waybar

# Reload Hyprland rules & confirm SUPER + K lists "Cupo AI Quota"
hyprctl reload
```

For full Arch, CachyOS, NVIDIA WebKitGTK, Secret Service, and certification details, see [docs/LINUX-HYPRLAND.md](../../../../docs/LINUX-HYPRLAND.md).
