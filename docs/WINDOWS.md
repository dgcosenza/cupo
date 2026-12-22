# Cupo on Windows 11

Cupo brings full feature, visual, and privacy parity with macOS Cupo to **Windows 11** (and Windows 10 21H2+), built on **Tauri v2** + **Microsoft Edge WebView2** + **Rust (`cupo-core` & `cupo-probe`)**.

---

## Feature Parity with macOS Cupo

| Capability | macOS Cupo | Windows 11 Cupo |
| --- | --- | --- |
| Overview, Agent Detail, Forecast & Charts | SwiftUI native window | Native Tauri v2 window with PerMonitorV2 DPI & Windows 11 dark-mode titlebar |
| Menu Bar / System Tray | macOS Menu Bar + Popover | Windows System Tray icon + floating `360×540` popover anchored above Taskbar |
| Notifications | macOS UserNotifications | Native Windows Toast Notifications (threshold, reset, and pace warnings) |
| Credential Storage | macOS Keychain (read-only) | Windows Credential Manager (`Credential Vault`, read-only, in-memory only) |
| Automatic Providers & Templates | 21 automatic + 10+ templates + Custom | Same Rust core + Windows CLI/AppData path detection + WSL2 interop |
| Demo Mode | `Cupo --demo` (13 synthetic agents) | `cupo --demo` & `cupo-probe --demo --json` (zero files read, zero network) |
| Privacy & Data Directory | `~/Library/Application Support/Cupo` (`0700`) | `%LOCALAPPDATA%\Cupo` (user-only NTFS permissions, zero telemetry) |

---

## 1. Requirements

- **OS:** Windows 11 (22H2 or later recommended) or Windows 10 (21H2+, 64-bit).
- **WebView2 Runtime:** Pre-installed on every Windows 11 machine. If missing on Windows 10 or LTSC, install it via Winget:

```powershell
winget install --id Microsoft.EdgeWebView2Runtime -e
```

---

## 2. Installation

### Option A: Official NSIS / MSI Installer (Recommended)

Download the signed Cupo release installer (`Cupo_<version>_x64-setup.exe` for NSIS per-user install, or `Cupo_<version>_x64_en-US.msi` for enterprise/machine deployment) and run it. No Administrator privileges are required for the per-user NSIS installer.

### Option B: PowerShell Helper Script (`install-windows.ps1`)

[desktop/packaging/windows/install-windows.ps1](../desktop/packaging/windows/install-windows.ps1) works on both **PowerShell 7 (`pwsh`)** and built-in **Windows PowerShell 5.1**, requires **no Administrator elevation**, verifies Microsoft Edge WebView2 Runtime, installs `cupo.exe` and `cupo-probe.exe` into `%LOCALAPPDATA%\Programs\Cupo`, adds that folder to your User `PATH`, and creates a Start Menu shortcut:

```powershell
# Check Windows version & WebView2 prerequisite without changing anything
.\desktop\packaging\windows\install-windows.ps1 -CheckOnly

# Install Cupo + cupo-probe and register silent startup in System Tray
.\desktop\packaging\windows\install-windows.ps1 -RegisterStartup

# Install from a custom extracted release folder
.\desktop\packaging\windows\install-windows.ps1 -SourceDir "$env:USERPROFILE\Downloads\cupo-win64"

# Cleanly uninstall (preserves your history & settings in %LOCALAPPDATA%\Cupo)
.\desktop\packaging\windows\install-windows.ps1 -Uninstall

# Uninstall and also delete %LOCALAPPDATA%\Cupo
.\desktop\packaging\windows\install-windows.ps1 -Uninstall -PurgeData
```

### Option C: Building from Source on Windows

Prerequisites: Rust (`rustup`, MSVC toolchain), Node.js LTS, and Visual Studio Build Tools ("Desktop development with C++").

```powershell
npm --prefix desktop\ui ci
npm --prefix desktop\ui run build
cargo build --release --manifest-path desktop\Cargo.toml --workspace
.\desktop\packaging\windows\install-windows.ps1 -RegisterStartup
```

---

## 3. System Tray, Floating Popover & Shortcuts

- **Pinning the Tray Icon:** On Windows 11, open **Settings → Personalization → Taskbar → Other system tray icons** and toggle **Cupo** on so the quota indicator stays visible without opening the overflow chevron.
- **Left click** the tray icon to toggle the compact floating popover above the taskbar (listing every enabled agent's active windows, countdowns, and Refresh All / Open Cupo / Settings / Quit).
- **Right click** the tray icon for quick actions (Open Overview, Refresh All, Settings, Quit).
- **High-DPI & Dark Mode:** Cupo embeds [desktop/packaging/windows/cupo.manifest](../desktop/packaging/windows/cupo.manifest) declaring `PerMonitorV2` DPI awareness, UTF-8 active code page, long-path awareness, and Windows 11 Fluent Common Controls v6 so text and gauges stay razor-sharp across mixed 100%/150%/200% monitors.

### Windows Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `Ctrl+N` | Add Agent |
| `Ctrl+1` | Overview |
| `Alt+Ctrl+Down` / `Alt+Ctrl+Up` | Next / Previous agent |
| `Ctrl+R` | Refresh All |
| `Ctrl+Shift+R` | Refresh selected agent |
| `Ctrl+E` | Edit selected agent |
| `Ctrl+U` | Update Usage (manual / template agents) |
| `Ctrl+D` | Duplicate agent |
| `Ctrl+Backspace` | Delete agent |
| `Ctrl+Enter` | Save in Editor / Update Usage |
| `Ctrl+,` | Open Settings |

---

## 4. Windows Credential Manager Setup (API-Key Providers)

Cupo reads API keys for OpenRouter, DeepSeek, Moonshot AI, SiliconFlow, Synthetic, DeepInfra, StepFun, Resemble AI, Vercel AI Gateway, Z.AI, Hyperbolic, xAI, and Novita AI **read-only** from **Windows Credential Manager** (Generic Credentials). Keys are held strictly in memory for the single HTTPS request and never written to disk or logs.

### Adding an API Key via Windows Credential Manager UI

1. Press `Win + S` and open **Credential Manager** → **Windows Credentials**.
2. Click **Add a generic credential**.
3. Set **Internet or network address** to the Cupo service name (for example `cupo-openrouter` or `cupo-deepseek`), **User name** to `default`, and **Password** to your API key.

### Adding an API Key from PowerShell (Without Saving in Command History)

```powershell
$cred = Get-Credential -UserName 'default' -Message 'Enter your OpenRouter API key for Cupo'
$plain = [System.Net.NetworkCredential]::new('', $cred.Password).Password
cmdkey /generic:cupo-openrouter /user:default /pass:$plain | Out-Null
Remove-Variable plain, cred
```

---

## 5. Provider Detection & Default Windows Paths

Cupo detects installed agents offline without sending any request during discovery:

| Provider / Template | Default Windows Detection Path / CLI |
| --- | --- |
| Claude Code | `%USERPROFILE%\.claude\.credentials.json` & Windows Credential Manager (`Claude Code-credentials`); session logs in `%USERPROFILE%\.claude\projects\` |
| Codex | `%USERPROFILE%\.codex\auth.json` (or `%CODEX_HOME%`) |
| Antigravity | `agy.exe -p /usage --output-format json` (via PATH, `%LOCALAPPDATA%\Programs`, `%APPDATA%\npm`, `%USERPROFILE%\.cargo\bin`) |
| Gemini CLI | `%USERPROFILE%\.gemini\oauth_creds.json` |
| Grok Build | `%USERPROFILE%\.grok\auth.json` |
| OpenCode | `%LOCALAPPDATA%\opencode\opencode.db` (or `%USERPROFILE%\.local\share\opencode\opencode.db`), opened read-only |
| GitHub Copilot | `gh.exe auth token` (GitHub CLI) |
| Cursor *(template)* | `%LOCALAPPDATA%\Programs\cursor\Cursor.exe`, `cursor-agent`, or `%USERPROFILE%\.cursor` |
| Windsurf *(template)* | `%LOCALAPPDATA%\Programs\Windsurf\Windsurf.exe` or `%USERPROFILE%\.codeium\windsurf` |
| Kiro / Qwen / Kimi / Augment / Factory *(templates)* | CLI on PATH or `%USERPROFILE%\.kiro`, `.qwen`, `.kimi`, `.augment`, `.factory` |

Every path and executable location can be overridden per agent under **Edit → Data Source**.

---

## 6. WSL2 Interop Notes

Many Windows 11 developers run Claude Code, Codex, Gemini CLI, or OpenCode inside **WSL2** (Ubuntu, Arch, CachyOS-WSL). Cupo supports two clean workflows:

1. **Monitor WSL2 agents directly from native Windows Cupo:**
   Open an agent's **Edit → Data Source** settings and point its home/credentials folder or database to the WSL2 UNC path:
   - Claude Code credentials: `\\wsl$\Ubuntu\home\<username>\.claude\.credentials.json`
   - Codex home: `\\wsl$\Ubuntu\home\<username>\.codex`
   - Gemini CLI home: `\\wsl$\Ubuntu\home\<username>\.gemini`
   - OpenCode database: `\\wsl$\Ubuntu\home\<username>\.local\share\opencode\opencode.db`
   *(Replace `Ubuntu` with your distro name from `wsl -l -q`.)*
2. **CLI diagnostics inside WSL2:**
   Build or install the Linux `cupo-probe` binary inside WSL2 to inspect WSL-native CLIs (`cupo-probe --scan`, `cupo-probe --tokens --json`).

> [!TIP]
> Keep `CUPO_DATA_DIR` on a native NTFS folder (the default `%LOCALAPPDATA%\Cupo`) rather than inside `\\wsl$\` so file locking (`cupo.lock`) and atomic writes remain fast and reliable even when WSL2 is stopped.

---

## 7. Windows Toast Notifications

Cupo delivers native Windows 11 Toast notifications for:

- **Warning thresholds** (up to 3 configurable levels between 50% and 99%; defaults 80% and 95%)
- **Window resets** (when a window that was at least 50% used resets)
- **Pace warnings** (once per window when current usage is on track to exhaust the limit before reset)

Notifications respect **Windows Focus Assist / Do Not Disturb**. To ensure Cupo notifications appear in Action Center, verify **Settings → System → Notifications → Cupo** is enabled, and test with **Settings → Notifications → Send Test Notification** (disabled in `--demo` mode).

---

## 8. Privacy, Security & Data Folder

Windows Cupo enforces the exact same privacy guarantees as macOS Cupo:

- **Tokens stay in memory:** Never stored, cached, logged, or exported in backups or Copy Diagnostics.
- **Read-only:** Never modifies, moves, or deletes another tool's credentials, session logs, or OpenCode database.
- **Zero telemetry:** No analytics, no crash reporters, no background update pings, and HTTP redirects are refused so Bearer tokens can never leak to another host.
- **Data folder:** `%LOCALAPPDATA%\Cupo` (override via `CUPO_DATA_DIR` or `--data-dir <path>`), storing `accounts.json`, `snapshots.json`, `history\<agent-id>.jsonl`, `token-ledger.json`, `settings.json`, `notifications.json`, and `cupo.lock` with user-only NTFS access. No sign-in token is ever written to any of these files.

---

## 9. Troubleshooting

- **WebView2 error on startup:** Run `.\desktop\packaging\windows\install-windows.ps1 -CheckOnly` to verify WebView2 Runtime is installed, or run `winget install --id Microsoft.EdgeWebView2Runtime -e`.
- **SmartScreen prompt on unsigned local builds:** Local builds from source are not Authenticode-signed. Official release installers use code signing; for your own local build, click **More info → Run anyway** or unblock via `Unblock-File "$env:LOCALAPPDATA\Programs\Cupo\cupo.exe"`.
- **CLI tool not found (`gh`, `agy`, `claude`, `codex`):** GUI apps inherit your User/System PATH from login. Restart Cupo after installing a new CLI, or set the exact `.exe` / `.cmd` path in the agent's **Edit → Data Source** settings.
- **Verify without touching real accounts:** Run `cupo --demo` or `cupo-probe --demo --json` to confirm rendering, tray popover, and formatting with 13 synthetic agents.
