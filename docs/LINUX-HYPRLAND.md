# Cupo on Linux — Certified for Hyprland, Omarchy & CachyOS

Cupo brings full feature, visual, and privacy parity with macOS Cupo to Linux desktops, with **first-class certification for Hyprland** — specifically tuned and verified for **Omarchy** and **CachyOS** (as well as vanilla Arch Linux).

---

## Feature Parity with macOS Cupo

| Capability | macOS Cupo | Linux Hyprland (Omarchy / CachyOS) |
| --- | --- | --- |
| Overview, Agent Detail, Forecast & Charts | SwiftUI native window | Tauri v2 native Wayland window (`net.fnxlabs.cupo`) |
| Menu Bar / Status Bar | macOS Menu Bar + Popover | Waybar `"custom/cupo"` module + StatusNotifier tray + pinned floating popover (`360×540`) |
| Global Toggle Shortcut | Menu bar click | `SUPER + SHIFT + U` popover toggle, `SUPER + ALT + U` Overview (`bindd` in Omarchy `SUPER + K`) |
| Automatic Providers & Templates | 21 automatic + 10+ templates + Custom | Same core Rust engine (`cupo-core` + `cupo-probe`) |
| Credential Storage | macOS Keychain (read-only) | Freedesktop Secret Service (`gnome-keyring`, `kwallet`, `keepassxc`) via `libsecret` (read-only) |
| Notifications | UserNotifications | Freedesktop D-Bus notifications via **Mako** (Omarchy) or **SwayNC** (CachyOS) |
| Demo Mode | `Cupo --demo` (13 synthetic agents) | `cupo --demo` & `cupo-probe --demo --waybar` (zero files read, zero network) |
| Privacy & Data Directory | `~/Library/Application Support/Cupo` (`0700`) | `${XDG_DATA_HOME:-~/.local/share}/cupo` (`0700`, files `0600`) |

---

## 1. One-Command Install

### Arch Linux, Omarchy & CachyOS (PKGBUILD)

Build and install both `cupo` (GUI + smart Wayland launcher) and `cupo-probe` (CLI + Waybar module) with full distro compiler optimizations:

```bash
cd desktop/packaging/linux/arch
makepkg -si
```

On **CachyOS**, the `PKGBUILD` preserves your `/etc/makepkg.conf` `x86-64-v3` / `x86-64-v4` `CFLAGS`, `CXXFLAGS`, `LDFLAGS`, and `RUSTFLAGS` automatically without clobbering them.

### Wire Up Hyprland, Omarchy & Waybar (Idempotent & Atomic)

Run the Hyprland certification installer — it auto-detects **Omarchy** (`~/.local/share/omarchy` / `~/.config/omarchy`) and **CachyOS** (`/etc/os-release`), backs up any existing config file before editing, and never clobbers your custom rules:

```bash
# Auto-detect Omarchy, CachyOS, or generic Hyprland
desktop/packaging/linux/install-hyprland.sh

# Or target a specific profile explicitly
desktop/packaging/linux/install-hyprland.sh --omarchy
desktop/packaging/linux/install-hyprland.sh --cachyos

# Dry-run diagnostics without modifying any files
desktop/packaging/linux/install-hyprland.sh --check-only

# Cleanly uninstall all Cupo-managed drop-ins (keeps your quota history)
desktop/packaging/linux/install-hyprland.sh --uninstall
```

### Runtime Dependencies

| Package | Role |
| --- | --- |
| `webkit2gtk-4.1`, `gtk3` | Native Wayland WebView & window shell |
| `libayatana-appindicator` | Waybar / StatusNotifier tray integration |
| `sqlite` | Read-only OpenCode database inspection |
| `libsecret` | Secret Service (`gnome-keyring` / `kwallet`) lookup |
| `hicolor-icon-theme`, `xdg-utils` | App icon theme & browser/folder open |
| `hyprland`, `waybar` *(optional)* | Certified window rules, floating popover, and bar module |
| `mako` or `swaync` *(optional)* | Quota threshold, reset, and pace warning notifications |

---

## 2. First-Class Omarchy Integration

All Omarchy drop-ins are installed to `/usr/share/cupo/omarchy/` (via `PKGBUILD`) and wired into `~/.config/` by `install-hyprland.sh --omarchy`.

### Waybar Module (`custom/cupo`)

Add `"custom/cupo"` to `"modules-right"` in `~/.config/waybar/config.jsonc` and merge the module from [desktop/packaging/linux/omarchy/waybar-module.jsonc](../desktop/packaging/linux/omarchy/waybar-module.jsonc):

```jsonc
"custom/cupo": {
  "exec": "cupo-probe --waybar",
  "exec-if": "command -v cupo-probe >/dev/null 2>&1",
  "return-type": "json",
  "interval": 60,
  "signal": 12,
  "format": "{}",
  "tooltip": true,
  "on-click": "cupo --toggle-popover",
  "on-click-right": "pkill -RTMIN+12 waybar",
  "on-click-middle": "cupo"
}
```

- **Left click**: toggles the pinned floating Cupo Popover right below Waybar.
- **Right click**: triggers instant refresh via `RTMIN+12` without waiting for the 60s interval.
- **Middle click**: opens the full Cupo Overview window.

### Omarchy Dynamic Theme Sync

Omarchy dynamically rewrites `~/.config/omarchy/current/theme/waybar.css` whenever you switch themes (`omarchy-theme-set` or `SUPER + CTRL + SHIFT + SPACE`).

In `~/.config/waybar/style.css`, keep Omarchy's active theme `@import` first, followed by Cupo's stylesheet:

```css
@import "../omarchy/current/theme/waybar.css";
@import "cupo.css";
```

`cupo.css` inherits `@foreground` for base text and hover contrast while preserving Cupo's semantic severity states:

- `.cupo-normal` (`#34d399` emerald — `< 60%` used)
- `.cupo-elevated` (`#60a5fa` sky — `60%–79%` used)
- `.cupo-warning` (`#fbbf24` amber + soft tint — `80%–94%` used)
- `.cupo-critical` (`#f9623e` orange-red + soft tint — `>= 95%` used)
- `.cupo-offline` (`#94a3b8` muted — offline, stale, or needs sign-in)

### Keybind Cheatsheet (`SUPER + K`) & Silent Autostart

- **`~/.config/hypr/bindings.conf`** sources `hypr-bindings.conf`, using Omarchy's `bindd` convention (`unbind` + `bindd = SUPER SHIFT, U, Cupo AI Quota, exec, cupo --toggle-popover`), so Cupo appears automatically in Omarchy's `SUPER + K` keybind cheatsheet and never double-fires!
- **`~/.config/hypr/autostart.conf`** sources `hypr-autostart.conf` (`exec-once = cupo --tray`), starting Cupo quietly in the tray/Waybar without stealing focus on login.

> [!NOTE]
> Use **either** Hyprland `exec-once = cupo --tray` **or** `systemctl --user enable --now cupo.service` — not both at once. Cupo holds a lockfile (`cupo.lock`) in its data directory to prevent concurrent instances from competing over state.

---

## 3. Hyprland Window Rules (v0.45+ / v0.5x & v0.53+)

[desktop/packaging/linux/hyprland/cupo.conf](../desktop/packaging/linux/hyprland/cupo.conf) configures:

- **Main window** (`class:^(net\.fnxlabs\.cupo)$`): minimum size `920×620`, subtle `popin 92%` animation, tiles cleanly alongside your editor/terminal (with commented centered-float rules if preferred).
- **Floating popover** (`class:^(net\.fnxlabs\.cupo-popover)$` and fallback `title:^(Cupo Popover)$`): `float`, `pin`, `stayfocused`, `size 360 540`, anchored cleanly top-right below Waybar (`move 100%-376 48`), `rounding 12`, `noborder`, `nodim` (`dimaround` off so your active workspace stays readable), and `animation popin 85%`.

For **CachyOS / Arch rolling users running Hyprland v0.53+**, `cupo.conf` also includes the exact drop-in named `windowrule { ... }` block syntax right inside the file.

---

## 4. NVIDIA, AMD & Intel WebKitGTK Wayland Tuning

`/usr/bin/cupo` is a smart Wayland launcher ([cupo-wayland.sh](../desktop/packaging/linux/launcher/cupo-wayland.sh)) that invokes `/usr/lib/cupo/cupo-bin` with zero-flicker defaults:

1. Detects `HYPRLAND_INSTANCE_SIGNATURE`, `WAYLAND_DISPLAY`, or `XDG_SESSION_TYPE=wayland` and exports `GDK_BACKEND=wayland` (native crisp HiDPI rendering — never blurry XWayland).
2. Detects NVIDIA GPUs (`/proc/driver/nvidia/version`, `/sys/module/nvidia_drm`, `/dev/nvidia0`) and Hyprland/Wayland sessions, setting `WEBKIT_DISABLE_DMABUF_RENDERER=1` by default to prevent known WebKitGTK 2.42+ blank, white, or flickering window bugs across **NVIDIA, AMD, and Intel** on Hyprland.
3. Preserves `XDG_DATA_HOME`, `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, and `CUPO_DATA_DIR`, forwarding all CLI flags (`--demo`, `--popover`, `--toggle-popover`, `--tray`, `--data-dir`) verbatim.

### Opting Back Into DMA-BUF or Debugging

```bash
# Inspect exact launcher decisions without starting the GUI
cupo --print-wayland-env

# Log Wayland/NVIDIA detection to stderr on launch
CUPO_DEBUG_WAYLAND=1 cupo --demo

# Power users on Mesa/AMD wanting to test hardware DMA-BUF WebKitGTK rendering
CUPO_WEBKIT_DMABUF=1 cupo
```

---

## 5. Secret Service Setup (`gnome-keyring` / `kwallet`)

Cupo reads API keys (OpenRouter, DeepSeek, Moonshot AI, SiliconFlow, Synthetic, DeepInfra, StepFun, Resemble AI, Vercel AI Gateway, Z.AI, Hyperbolic, xAI, Novita AI) and optional Claude Code credentials **read-only** from your Linux Secret Service via `libsecret`. Tokens stay strictly in memory for the duration of a single HTTPS request and are never written to disk or logs.

### Verify Your Secret Service Daemon

```bash
# Install on Arch / Omarchy / CachyOS (GNOME Keyring is standard on Omarchy)
sudo pacman -S gnome-keyring libsecret

# Verify D-Bus Secret Service responds
secret-tool search service cupo 2>&1 || true
```

### Storing an API Key for Cupo

```bash
# Example: OpenRouter API key (interactive prompt — never puts key in shell history!)
secret-tool store --label="Cupo OpenRouter API Key" service cupo-openrouter account default

# Example: DeepSeek API key
secret-tool store --label="Cupo DeepSeek API Key" service cupo-deepseek account default
```

On **CachyOS KDE / Hyprland with KWallet**, ensure KWallet's Secret Service integration (`org.freedesktop.secrets`) is enabled in KDE Wallet settings.

---

## 6. Linux Provider Paths & `ai-rewire` Integration

Cupo detects local AI tools offline without sending any network request:

| Provider | Default Linux Location |
| --- | --- |
| Claude Code | Secret Service (`Claude Code-credentials`) or `~/.claude/.credentials.json`; session logs in `~/.claude/projects/` |
| Codex | `~/.codex/auth.json` (or `$CODEX_HOME`) |
| Antigravity | `agy -p /usage --output-format json` |
| Gemini CLI | `~/.gemini/oauth_creds.json` |
| Grok Build | `~/.grok/auth.json` |
| OpenCode | `~/.local/share/opencode/opencode.db` (read-only) & `~/.local/share/opencode/log/opencode.log` |
| GitHub Copilot | `gh auth token` |
| Cursor / Windsurf / Kiro / Qwen / Kimi / Augment / Factory | `~/.cursor`, `~/.codeium/windsurf`, `~/.kiro`, `~/.qwen`, `~/.kimi`, `~/.augment`, `~/.factory` |

### `ai-rewire` Integration

If you use `ai-rewire` to maintain a shared AI memory store (`~/AI-Brain`) across Claude Code, Codex, Gemini CLI, Cursor, and Copilot on Linux, Cupo's **Settings → Privacy & Data → AI-Rewire** triggers `ai-rewire run` directly (disabled automatically in `--demo` mode) and never stores or transmits `ai-rewire` output.

---

## 7. Automated Hyprland Certification Matrix

Run the automated 10-gate certification suite locally or in CI:

```bash
desktop/scripts/certify-hyprland.sh
# In CI once cupo-probe is compiled:
desktop/scripts/certify-hyprland.sh --require-probe
```

| Gate | Scope Verified |
| --- | --- |
| 1 | `bash -n` & `shellcheck -S warning` (0 warnings) on all shell scripts + `cupo-wayland.sh` env smoke test |
| 2 | XDG Desktop Entry spec (`net.fnxlabs.cupo.desktop`, `StartupWMClass`, `Categories`, `Actions`) |
| 3 | Hardened `systemd --user` unit (`cupo.service`, `hyprland-session.target` ordering, `NoNewPrivileges`, `PrivateTmp`) |
| 4 | Hyprland window rules (`v0.45+`/`v0.5x` + `v0.53+` notes), Omarchy autostart, and 5-field `bindd` syntax |
| 5 | Omarchy Waybar JSONC (`custom/cupo`, `RTMIN+12`) & theme-compatible CSS (all 5 severity classes) |
| 6 | Arch / CachyOS / Omarchy `PKGBUILD` syntax, required deps, CachyOS flag preservation, install map & `.SRCINFO` sync |
| 7 | Cross-platform App Icon suite (`16`–`512` PNGs, `cupo.svg`, `cupo-symbolic.svg`, multi-res `icon.ico`) |
| 8 | Windows 11 PerMonitorV2 manifest & PowerShell installer sanity |
| 9 | Zero-secrets & personal-path hygiene scan across packaging & docs |
| 10 | Live `cupo-probe` contract (`--demo --waybar`, `--demo --json` 13 agents, `--hyprland-check --json`) |

---

## 8. Troubleshooting

- **Blank or flickering Cupo window on Hyprland (especially NVIDIA):** Confirm you are launching `/usr/bin/cupo` (the wrapper) rather than `/usr/lib/cupo/cupo-bin` directly, and check `cupo --print-wayland-env` shows `WEBKIT_DISABLE_DMABUF_RENDERER=1`.
- **Waybar does not show `custom/cupo`:** Verify `command -v cupo-probe` resolves in your login shell PATH, run `cupo-probe --demo --waybar` to inspect output, and restart Waybar (`omarchy-restart-waybar` on Omarchy or `pkill waybar && waybar &`).
- **No desktop notifications on threshold/reset:** Ensure a Wayland notification daemon is running (`pgrep -a mako` on Omarchy or `pgrep -a swaync` on CachyOS) and test via **Settings → Notifications → Send Test Notification**.
- **Keyring locked or timeout:** Unlock your login keyring (`gnome-keyring` auto-unlocks via PAM on display manager login; on TTY/start-hyprland logins, ensure `pam_gnome_keyring.so` is configured in `/etc/pam.d/login`).
- **Diagnostics:** Run `cupo-probe --hyprland-check --json` or `cupo-probe --scan --json` for a secret-free environment report.
