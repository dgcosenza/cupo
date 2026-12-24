# Cupo

Cupo is a native macOS app that shows, for each AI agent you track, how much of each usage window (such as an agent’s five-hour session limit or its weekly limit) is left and when that window resets. It reads the sign-in and local data that each agent’s own tool already keeps on this Mac, and where a provider offers no way to read usage, you enter the figures by hand.

![The Cupo overview window, showing one card per agent](docs/images/overview.png)

## Features

- **Overview.** One card per agent, with a gauge or row for each usage window, the share left or used, the time until the reset and a forecast. The forecast is hidden while the latest refresh did not succeed, and for a paused agent. The Overview recalculates the windows every 30 seconds, so a window whose reset has passed shows as fresh without waiting for a refresh. A warning banner appears when Cupo cannot read or save part of its data.
- **Agent detail.** For each window: a large gauge with the reset as a countdown and as a clock time, a bar for the elapsed part of the window when its start is known, the forecast, the tokens counted for the window, and a chart of the current period against a dashed line for even pace. A window that has not started has no chart. The provider’s facts, a note on how the windows behave and where the data comes from, and your own notes follow.
- **Tokens on this Mac.** For Claude Code and Codex, Cupo counts the tokens that the session logs on this Mac record for each window and shows them beside the percentage, for example "≈ 2.5M tokens left · 14.2M used on this Mac". The total counts fresh input, output and cache writes; context that was only re-read from a prompt cache is left out of it and appears in the detail’s breakdown. The tokens left are an estimate, shown only between 5% and 99.5% used. A token budget that you set for OpenCode gives an exact remainder. The menu bar popover leaves the figures out.
- **Forecast.** Cupo projects each window’s usage to its reset from recent history, and says whether the window is on pace to reach a level by the reset, will run out before it, or has had no recent usage. A forecast needs at least two readings from the current period that span ten minutes, or, when the window’s length is known, five percent of the window to have elapsed.
- **Menu bar item.** A gauge, with the percentage if you choose, for the window closest to its limit across your enabled agents, or for one agent you select. The popover lists the windows of each enabled agent and the next reset, and offers Refresh All, Open Cupo, Settings and Quit.
- **Notifications.** A notification when a window reaches one of your warning levels, when a window that was at least half used resets, and when a window is on course to run out before it resets (a pace warning, once per window). You choose one to three warning levels between 50% and 99% (80% and 95% by default). Each event is delivered once for each window period.
- **Agents.** Add, edit, pause, duplicate, reorder and delete agents. Cupo never adds an agent by itself: on the first launch it lists the agents it found on this Mac and you choose which to track; after an update it asks once about the agents that are new; and "Scan for Agents…" looks again when you ask. Custom agents, templates and the Gemini app track windows that you enter by hand, and Update Usage enters the current figures of those windows in one sheet.
- **Finding an agent.** The sidebar’s search field filters by agent name, provider or vendor, ignoring case and accents; drag-to-reorder waits until the search is cleared. Next Agent (⌥⌘↓) and Previous Agent (⌥⌘↑) visit the agents the sidebar is showing, wrapping around the ends.
- **Backup and export.** Settings › Privacy & Data exports the agents and settings as one readable JSON backup, restores one after a confirmation, and exports every stored usage sample as CSV for a spreadsheet. A backup holds no sign-in token and no usage history.
- **Diagnostics.** Copy Diagnostics, in an agent’s context menu and in the Agent menu, copies a plain-text report of the provider, status, windows and reset times for a bug report. It leaves out sign-in tokens, account labels and notes.
- **Reset times.** Reset times are rounded to the nearest minute, so a countdown and the clock time always agree. They follow the system’s clock setting, or a 12-hour or 24-hour clock that you choose. A window whose reset is unknown shows no countdown.
- **Display.** Show the share left or the share used, and choose the System, Light or Dark appearance. The Dock icon can show the percentage of the most constrained window; it is off by default.
- **Motion.** Gauges and buttons move briefly in answer to what you do. With Reduce Motion on, only opacity changes, and nothing loops, except the refresh arrow while a refresh runs.
- **Helper tools.** Each command-line tool that Cupo starts runs in a macOS sandbox that refuses to read, list or change the Desktop, Documents, Downloads, Movies, Music, Pictures, Library/Mobile Documents and Library/CloudStorage folders, so checking usage does not trigger a system prompt for them. The guarantee has one exception: when a path that a tool needs lies inside one of these folders, for example a sign-in folder that you keep in Documents, that whole folder is not protected from the tools. Keep such folders outside the protected ones to keep the guarantee.
- **Demo mode.** Shows thirteen synthetic agents, with a paused agent, a failed refresh and a window that has not been entered. It reads no provider file, runs no tool, makes no request, sends no notification, never asks for notification permission, changes no login item and saves nothing.

| Agent detail | Menu bar | Editor |
| --- | --- | --- |
| ![Agent detail with history charts](docs/images/detail.png) | ![Menu bar popover](docs/images/menubar.png) | ![Agent editor](docs/images/editor.png) |

## Agents read automatically

Cupo reads twenty-one agents by itself. Each is detected offline from its own files, keychain item, application or command-line tool, and nothing is requested during detection. The Data Source section of each agent’s editor shows the paths, service names, tool locations and budgets that can be changed.

| Agent (vendor) | Windows reported | Where the reading comes from | When the sign-in has expired | Checked against a real account |
| --- | --- | --- | --- | --- |
| Claude Code (Anthropic) | 5-hour window; Weekly; Weekly · Opus and Weekly · Sonnet; any other weekly limit that the provider lists. | The keychain item `Claude Code-credentials` (its name can be changed), or `~/.claude/.credentials.json` when that item does not exist. A credentials file set for the agent is used alone. Usage comes from `api.anthropic.com`. Tokens are counted from the logs under `~/.claude/projects`. | Cupo runs `claude -p /usage` (45-second limit) so that the CLI renews its own session, then reads the sign-in again. If it is still expired, or no `claude` executable is found, the agent needs sign-in. | Checked on 13 October 2026 (Pro plan). |
| Codex (OpenAI) | 5-hour window; Weekly; Daily for a 24-hour window; any other length as a custom window. Limit resets and credits are shown as facts. | `~/.codex/auth.json`, or the Codex home set for the agent. Usage comes from `chatgpt.com`. Tokens are counted from the session logs in the Codex home. | On HTTP 401 or 403, Cupo asks the Codex CLI (`codex app-server`, 30-second limit) for the limits, so that the CLI renews its own session. | Checked on 13 October 2026 (Plus plan). |
| Antigravity (Google) | One window per quota bucket that the CLI reports, grouped by model group. | The `agy` command-line tool, run as `agy -p /usage --output-format json` (45-second limit). Cupo never reads the Antigravity token and makes no network request for this agent. | Cupo renews nothing. When the CLI reports that you are not signed in, the agent needs sign-in. | Checked on 13 October 2026. |
| Gemini CLI (Google) | One window per limit, titled with the model names that share it. A limit that resets within 26 hours is daily. | `~/.gemini/oauth_creds.json`, or the Gemini home set for the agent. Quota comes from `cloudcode-pa.googleapis.com`. | Cupo renews the short-lived Google access token in memory, with the public OAuth client of the installed CLI, and writes nothing back. If Google rejects the sign-in, the agent needs sign-in. | Not checked: the account used has no Gemini CLI plan. The quota request’s shape is reconstructed from the CLI’s source. |
| Grok Build (xAI) | One billing-period window, titled by its period. Product shares are shown as a fact. | `~/.grok/auth.json`, or the Grok home set for the agent. Billing comes from `cli-chat-proxy.grok.com`. The plan name comes from `settings_cache.json`. | Cupo runs `grok models` (30-second limit) so that the CLI renews its session, then reads `auth.json` again. If the session is still expired, the agent needs sign-in. | Checked on 13 October 2026 (SuperGrok plan). |
| Grok Bot (xAI) | One weekly window, as last recorded by the Grok Bot app. | The app’s weekly-usage cache in `~/Library/Application Support/Grok Bot`. No request is made and no tool is run. | Not applicable. The app’s last recorded reading is shown, labelled as coming from the local cache. | Checked on 13 October 2026. |
| OpenCode (OpenCode) | The last 5 hours, today and this week, as facts; the models used this week; the newest free-model rate-limit failure, from OpenCode’s log. With an OpenRouter key saved for OpenCode: the free-model requests, the spending limit and the account’s credit. The daily and weekly token budgets that you set. | OpenCode’s own database, `~/.local/share/opencode/opencode.db`, read in read-only mode by the system `sqlite3` tool, and its log, `~/.local/share/opencode/log/opencode.log`, read from its end. When a key is saved, `openrouter.ai` is asked what it has left. | Not applicable. Cupo does not check a sign-in. When OpenCode has not created its database, the agent is unavailable until you run `opencode` once. | Checked on 16 October 2026, including the OpenRouter free allowance, the credit and the log. |
| OpenRouter (OpenRouter) | The key’s spending limit as a window when it has one; usage and credit as facts. | An OpenRouter API key read from the macOS keychain, then `openrouter.ai`. The key is used in memory only. | Not applicable. When the key is missing or rejected, the agent needs setup or sign-in. | Not checked: rests on fixtures of the documented shape. |
| DeepSeek (DeepSeek) | No window; the account balance as facts. | A DeepSeek API key read from the macOS keychain, then `api.deepseek.com`. The key is used in memory only. | Not applicable. When the key is missing or rejected, the agent needs setup or sign-in. | Not checked: rests on fixtures of the documented shape. |
| GitHub Copilot (GitHub) | Monthly windows for premium requests, chat messages and completions, for each allowance that the plan limits. | The token of the account that the GitHub CLI (`gh`) is signed in to, from `gh auth token`, and then `api.github.com`. The token is used for one request and kept nowhere else. | Cupo does not renew the token. When `gh` has no sign-in, or GitHub rejects it, the agent needs sign-in: run `gh auth login`. | Checked on 13 October 2026 (Free plan). Paid plans rest on fixtures of the same shape. |
| Moonshot AI (Moonshot AI) | Balance facts, with attention when the available balance is not positive. | A Moonshot API key read from the macOS keychain, and then `api.moonshot.ai`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when Moonshot rejects it, the agent needs sign-in. | Not checked: experimental. |
| SiliconFlow (SiliconFlow) | Balance and account-status facts, with attention when the status is not normal. | A SiliconFlow API key read from the macOS keychain, and then `api.siliconflow.com`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when SiliconFlow rejects it, the agent needs sign-in. | Not checked: experimental. |
| Synthetic (Synthetic) | A subscription quota window and a renewal-time fact. | A Synthetic API key read from the macOS keychain, and then `api.synthetic.new`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when Synthetic rejects it, the agent needs sign-in. | Not checked: experimental. |
| DeepInfra balance (DeepInfra) | Balance facts (total, topped up, granted). | A DeepInfra API key read from the macOS keychain, and then `api.deepinfra.com`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when DeepInfra rejects it, the agent needs sign-in. | Not checked: experimental. |
| StepFun (StepFun) | Account balance facts. | A StepFun API key read from the macOS keychain, and then `api.stepfun.com`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when StepFun rejects it, the agent needs sign-in. | Not checked: experimental. |
| Resemble AI (Resemble AI) | Wallet facts (balance, auto top-up). | A Resemble AI API key read from the macOS keychain, and then `app.resemble.ai`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when Resemble AI rejects it, the agent needs sign-in. | Not checked: experimental. |
| Vercel AI Gateway (Vercel) | Credit balance facts in USD. | A Vercel AI Gateway API key read from the macOS keychain, and then `api.vercel.com`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when Vercel AI Gateway rejects it, the agent needs sign-in. | Not checked: experimental. |
| Z.AI GLM Coding Plan (Z.AI) | A 5-hour token-usage window. | A Z.AI API key read from the macOS keychain, and then `api.z.ai`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when Z.AI rejects it, the agent needs sign-in. | Not checked: experimental. |
| Hyperbolic credit balance (Hyperbolic) | Credit balance facts in USD. | A Hyperbolic API key read from the macOS keychain, and then `api.hyperbolic.xyz`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when Hyperbolic rejects it, the agent needs sign-in. | Not checked: experimental. |
| xAI prepaid credit (xAI) | A prepaid credit left fact in USD. | An xAI management API key read from the macOS keychain, and then `management-api.x.ai`. The key is used in memory only. Requires an xAI team ID. | Cupo does not renew the key. When the key is missing, the agent needs setup; when xAI rejects it, the agent needs sign-in. | Not checked: experimental. |
| Novita AI balance (Novita AI) | Balance facts in USD. | A Novita AI API key read from the macOS keychain, and then `api.novita.ai`. The key is used in memory only. | Cupo does not renew the key. When the key is missing, the agent needs setup; when Novita AI rejects it, the agent needs sign-in. | Not checked: experimental. |

Each check is described in [docs/VERIFICATION.md](docs/VERIFICATION.md): what was read, on which plan, and what was not checked.

For Claude Code and Codex, Cupo also reads the session logs on this Mac, for token counts only. From these logs it keeps only the token numbers, the timestamps and a request identifier.

### Provider definitions

`providers/definitions/` holds 30 definitions of further services that publish a usage, quota or balance source. Each has conformance cases under `providers/conformance/`, is written from the vendor’s documentation, and is marked `experimental`. Nine of these definitions (Synthetic, DeepInfra, StepFun, Resemble AI, Vercel AI Gateway, Z.AI, Hyperbolic, xAI prepaid credit and Novita AI balance) are read by the app as experimental declarative providers through a production schema-1 `DeclarativeProvider`. Each reads an API key from the macOS keychain, makes the definition’s HTTPS request(s) through `ProviderEnvironment`, and is discovered only when its keychain item exists. The remaining definitions have conformance cases, but no app provider reads them yet. See [providers/SCHEMA.md](providers/SCHEMA.md) for the format.

## Tracked by hand

Some agents expose no usage that Cupo can read. For these you enter the windows yourself. Cupo keeps the reset schedule and reads and sends nothing for them.

- **Custom Agent.** Any agent that you define, with the windows you choose.
- **Gemini app.** Google offers no way to read the chat usage of the Gemini app, so its 5-hour and weekly windows are entered from Gemini’s Usage Limits page.
- **Templates.** Ten well-known tools that Cupo recognizes on this Mac and tracks by hand. A template starts with the windows that its plans usually have. Plans differ, so you can change every window.

| Template | Vendor | Windows it starts with | Found on this Mac when |
| --- | --- | --- | --- |
| Cursor | Anysphere | Included usage, monthly on the billing day | `Cursor.app` is installed, or the `cursor-agent` command, or `~/.cursor` exists |
| Windsurf | Windsurf | Prompt credits, monthly on the billing day | `Windsurf.app` is installed, or `~/.codeium/windsurf` exists |
| ChatGPT | OpenAI | A 3-hour window and a weekly window (Codex is read automatically) | `ChatGPT.app` is installed |
| Qwen Code | Alibaba Cloud | Daily requests | The `qwen` command is installed, or `~/.qwen` exists |
| Kimi | Moonshot AI | Daily requests | The `kimi` command is installed, `Kimi.app` is installed, or `~/.kimi` exists |
| Perplexity | Perplexity | Pro searches, daily | `Perplexity.app` is installed |
| Kiro | Amazon Web Services | Credits, monthly on the billing day | `Kiro.app` is installed, or the `kiro-cli` command, or `~/.kiro` exists |
| Augment Code | Augment | Credits, monthly on the billing day | The `auggie` command is installed, or `~/.augment` exists |
| Factory Droid | Factory | Standard tokens, monthly on the billing day | The `droid` command is installed, or `~/.factory` exists |
| Groq | Groq | Daily usage | Nothing is detected automatically; add it by hand. |
| Mistral | Mistral AI | Monthly usage | Nothing is detected automatically; add it by hand. |

Detection checks only that a bundle, a command or a folder exists. Nothing is opened, read or run.

## Privacy and security

- **Tokens stay in memory.** A sign-in token is held in a local variable for the duration of one request. It is never stored, cached, logged or written to a file, and error messages contain no response body, no header and no token.
- **Read only.** Cupo reads the sign-in files of the tools you use, and the Claude Code keychain item. It never writes to, moves or deletes another tool’s files or keychain items. It does not renew the rotating sign-ins of Claude Code, Codex or Grok Build; their own tools renew them. The one exception is the Gemini CLI access token, which is renewed in memory and never written to disk.
- **No telemetry.** There are no analytics, no crash reports and no update checks. Cupo keeps no browser cookies and reads none. Redirects are refused, so a token is never sent to a second host.
- **Few hosts.** Requests go only to these hosts, and each request carries the header `User-Agent: Cupo/1.0 (macOS; personal usage monitor)`:

  | Host | What is sent | Used for |
  | --- | --- | --- |
  | `api.anthropic.com` | Bearer token | Claude Code usage |
  | `chatgpt.com` | Bearer token and the account identifier from `auth.json` | Codex usage |
  | `cloudcode-pa.googleapis.com` | Bearer access token and the Cloud project identifier | Gemini CLI plan and quota |
  | `oauth2.googleapis.com` | Refresh token, and the public OAuth client identifier and secret of the installed Gemini CLI | Gemini CLI access-token renewal |
  | `cli-chat-proxy.grok.com` | Bearer key | Grok Build billing |
  | `openrouter.ai` | Bearer OpenRouter key | OpenCode: the allowance and credit of the saved key |
  | `api.github.com` | The GitHub token in an `Authorization: token` header | GitHub Copilot allowances |
  | `openrouter.ai` | Bearer OpenRouter key | OpenRouter key limit and credit |
  | `api.deepseek.com` | Bearer DeepSeek key | DeepSeek account balance |
  | `api.moonshot.ai` | Bearer Moonshot API key | Moonshot AI balance |
  | `api.siliconflow.com` | Bearer SiliconFlow API key | SiliconFlow balance and account status |
  | `api.synthetic.new` | Bearer Synthetic API key | Synthetic subscription quota |
  | `api.deepinfra.com` | Bearer DeepInfra API key | DeepInfra balance |
  | `api.stepfun.com` | Bearer StepFun API key | StepFun account balance |
  | `app.resemble.ai` | Bearer Resemble AI API key | Resemble AI wallet |
  | `api.vercel.com` | Bearer Vercel AI Gateway API key | Vercel AI Gateway credits |
  | `api.z.ai` | Z.AI API key in `Authorization` header | Z.AI GLM Coding Plan quota |
  | `api.hyperbolic.xyz` | Bearer Hyperbolic API key | Hyperbolic credit balance |
  | `management-api.x.ai` | Bearer xAI management API key | xAI prepaid credit |
  | `api.novita.ai` | Bearer Novita AI API key | Novita AI balance |

- **Local tools.** Some readings run the official tool as a local process: `agy -p /usage` for each Antigravity reading, `/usr/bin/sqlite3` for each OpenCode reading, `gh auth token` for each GitHub Copilot reading, the keychain tool to check and read the Claude Code sign-in and the API-key keychain items of OpenRouter, DeepSeek, Moonshot AI, SiliconFlow and the declarative API-key providers, and `codex app-server`, `claude -p /usage` and `grok models` only when a session has expired or been rejected. Every such process runs confined, as described under Features. These are the only command-line tools that the readings start.
- **Data folder.** Cupo keeps its data in `~/Library/Application Support/Cupo`, or in the folder named by `CUPO_DATA_DIR` or `--data-dir`. The folder is created with mode 0700 and its files with mode 0600. It contains `accounts.json` (your agents, with their names, notes, manual windows and any settings you entered), `snapshots.json` (the latest reading of each agent, including the account label that the provider reported, usually an e-mail address, which the interface hides by default), `history/<agent id>.jsonl` (usage samples, kept for 45 days and at most 6,000 per agent), `token-ledger.json` (for each session log that Cupo has read, how far it was read and the token counts of each minute, with no text from the logs), `settings.json`, `notifications.json` and `cupo.lock`. No token is written to any of these files, and Cupo stores nothing in the keychain.
- **What Cupo never does.** It does not store, cache or log a token. It never calls an inference, onboarding or account-changing endpoint. It never writes to another tool’s files, keychain items, OpenCode’s database or OpenCode’s key files.
- **Why the app is not sandboxed.** Reading the sign-in files that other tools keep in your home folder, and the Claude Code keychain item, is the purpose of the app, and a sandboxed app cannot do that. The command-line tools that Cupo starts are sandboxed by Cupo itself, as described under Features.
- **Undocumented endpoints.** The usage endpoints are the providers’ own interfaces. They are not documented, may change without notice, and a change can stop a reading until Cupo is updated. Cupo is an independent tool and is not affiliated with Anthropic, OpenAI, Google, xAI, GitHub, OpenCode or Cursor.

## Requirements

- **macOS (Swift native app):** macOS 26 or later and Swift 6.2 or later with the Command Line Tools. Xcode is not required. The package declares `swift-tools-version: 6.2` and uses the Swift 5 language mode.
- **Linux (Hyprland / Omarchy / CachyOS), FreeBSD (Daemonarchy), & Windows 11 (Rust + Tauri v2 desktop app):** Rust 1.85+, Node.js 20+, and platform WebView libraries (WebKitGTK 4.1 on Linux/FreeBSD, WebView2 Runtime on Windows 11). Pure-Rust CLI-only builds (`cupo-probe`) require only Rust 1.85+.

## Cross-platform desktop (Linux, FreeBSD & Windows)

Cupo also ships a native Rust + Tauri v2 desktop shell (`desktop/`) sharing the same 44-provider catalog (14 built-in + 30 schema-1 declarative providers), local token ledger, forecast engine, 0700/0600 atomic storage, and zero-cookie privacy architecture as the macOS Swift app:

- **Linux (Hyprland, Omarchy & CachyOS):** Native Wayland support, floating `360×540` tray/Waybar popover (`cupo --toggle-popover`), live Omarchy dynamic theme watcher (`~/.config/omarchy/current/theme/`), `cupo-probe --waybar` Pango status bar module, systemd user service, and Arch/CachyOS `PKGBUILD`. See [docs/LINUX-HYPRLAND.md](docs/LINUX-HYPRLAND.md).
- **FreeBSD & Daemonarchy (Hyprland + Waybar):** First-class FreeBSD support with zero systemd dependencies, strict POSIX `/bin/sh` installer (`install-freebsd.sh`, including `--cli-only` for headless servers/jails), native FreeBSD Port (`desktop/packaging/freebsd/port/`), `/usr/local/bin` CLI discovery, XDG autostart + Hyprland `exec-once`, and live Daemonarchy/Omarchy dynamic theme watching (`~/.config/daemonarchy/current/theme/`). See [docs/FREEBSD-DAEMONARCHY.md](docs/FREEBSD-DAEMONARCHY.md).
- **Windows 11:** Native WebView2 + PerMonitorV2 DPI awareness, Windows Credential Manager integration, dynamic ring-gauge system tray icon with floating popover, WinRT toast notifications, and PowerShell / NSIS / MSI installation. See [docs/WINDOWS.md](docs/WINDOWS.md).

```sh
npm --prefix desktop/ui ci && npm --prefix desktop/ui run build
cargo test --manifest-path desktop/Cargo.toml --workspace
cargo build --release --manifest-path desktop/Cargo.toml --workspace
bash desktop/scripts/certify-hyprland.sh --require-probe
sh desktop/scripts/certify-freebsd-daemonarchy.sh --require-probe
```

## Build, test and install

Use the scripts, not `swift build` or `swift test`: `Scripts/env.sh` selects the macOS 26 SDK and passes the Swift Testing plugin path that the Command Line Tools need, and the scripts source it.

```sh
Scripts/setup-signing.sh                            # create persistent "Cupo Local Signing" cert once (macOS)
Scripts/build.sh                                    # debug build
Scripts/build.sh release                            # release build
Scripts/test.sh                                     # the whole test suite
Scripts/test.sh --filter Codex                      # only the tests whose names match
Scripts/bundle.sh [--open]                          # build/Cupo.app, with build/cupo-probe beside it
Scripts/install.sh [--no-launch] [--skip-build]     # install into /Applications, or ~/Applications
```

`Scripts/install.sh` quits only the copy that it replaces, and it checks the bundle before it installs anything. Set `CUPO_INSTALL_DIR` to install into another folder. `CUPO_JOBS` sets the number of parallel compile jobs (default 2). `CUPO_VERSION` and `CUPO_BUILD` stamp the version of the bundle.

On a local Mac, `Scripts/bundle.sh` signs the bundle with a persistent code-signing identity (`Developer ID Application` / `Apple Development` if present, otherwise a 10-year local `Cupo Local Signing` certificate created once in `~/Library/Keychains/cupo-signing.keychain-db` by `Scripts/setup-signing.sh`), giving `Cupo.app` a stable certificate-bound Designated Requirement so macOS Full Disk Access (for Gemini Chrome cookies), Keychain ACLs, Notifications, and Login Items survive rebuilds and updates. Set `CUPO_CODESIGN_IDENTITY=-` to force ad-hoc signing (the default in headless CI).

To run the debug build in demo mode, use `.build/debug/Cupo --demo`. The visual checks in `docs/CONTRIBUTING.md` always use demo mode.

## cupo-probe

`cupo-probe` is a command-line diagnostic for the maintainer. For each provider it runs the same detection and the same usage fetch as the app, with your real sign-ins, and prints a report. Use it to find out why an agent shows a particular status, not for routine monitoring. It never prints a token, and it prints an account label only when you ask for it.

```sh
cupo-probe [--json] [--show-account] [<provider kind> …]   # check the providers
cupo-probe --tokens [--json] [<provider kind> …]            # count the tokens in the session logs
cupo-probe --scan [--json]                                  # list the agents found on this Mac; adds nothing
```

- With no kinds, every provider except the hand-maintained one (`manual`) is checked, one after another. Name `manual` to check it too.
- `--tokens` counts the tokens of Claude Code and Codex for the last 5 hours, the last 24 hours and the last 7 days. A count that still has unread data after 60 calls is reported as incomplete, with no figures.
- `--scan` prints each agent kind that the app reads with its detection sentence, and each template that is found on this Mac. It checks no usage.
- `--json` prints JSON instead of the text report: one array with an object per provider, or one object for `--scan`. The keys are listed in `docs/PROVIDERS.md`.
- Exit status: 0 for a report or the help text, including when a provider reports an error. 2 for an unknown option or kind, or for an option that does not apply to the command, in which case nothing is checked.

The values in this example are invented, and the countdowns assume that the run took place at 2026-10-11T15:53:20Z:

```
Codex (codex)
  Detected: yes. Signed in — credentials found in ~/.codex.
  Plan: Plus
  Source: liveAPI
  Windows:
    5-hour window | used 37% | left 63% | resets 2026-10-11T18:53:20Z (3h 00m)
    Weekly | used 12% | left 88% | resets 2026-10-16T15:53:20Z (5d 00h)
  Facts:
    Limit resets available: 2
```

## Using the app

### Agents

- **Add.** Choose Add Agent (⌘N). The gallery has three groups: the agents Cupo reads automatically, each marked "Detected on this Mac" or "Not found"; the templates tracked by hand, with a search field; and the Custom Agent. Choose one to open its form. Cancel closes the sheet with Escape and asks first when there are unsaved changes. Scan This Mac, in the same gallery, lists the agents on this Mac that have no account yet.
- **Edit.** Choose Edit… (⌘E). Saving changes only the fields that you edited, so a change made elsewhere in the meantime is kept. The Data Source section has one field for each setting: Claude Code offers Keychain service, Credentials file and Claude executable; Codex, Gemini CLI and Grok Build offer their home folder and their executable; Antigravity offers its CLI; GitHub Copilot offers the GitHub CLI; Grok Bot offers its data folder; OpenCode offers its daily and weekly token budgets, its database and its provider keys file. An empty field restores the default. Test Connection reads the agent once and lists the windows that it finds, or the error with the next step. It changes no stored reading, and it is not offered for an agent tracked by hand.
- **Update Usage.** For a custom agent or a template, Update Usage (⌘U) opens a sheet with a Used slider and a Resets picker for each window. Save writes only the windows that you changed. A window whose usage has not been entered shows an em dash.
- **Refresh.** Refresh All (⌘R) refreshes every enabled agent, and no more than three provider reads run at once. Refresh Selected (⇧⌘R) refreshes the agent you are looking at, if it is enabled.
- **Pause.** Choose Disable from the context menu or the More menu, or switch off Track this agent in the editor. Cupo never refreshes a paused agent automatically. Its card is dimmed and its subtitle reads Paused. Choose Enable to resume.
- **Duplicate.** Choose Duplicate (⌘D). The copy is named after the original, for example "Codex copy", with a number when that name is taken. It keeps the original’s settings and manual windows. A copy reads the same sign-in as the original, so pause one of them if you do not want two readings of one account.
- **Reorder.** Drag an agent in the sidebar. The Overview and the menu bar popover follow the same order. Sort Agents by Name in the View menu puts the whole list in ascending name order, comparing the names as your language does.
- **Find.** Type in the sidebar’s search field to filter by agent, provider or vendor. Next Agent (⌥⌘↓) and Previous Agent (⌥⌘↑) move through the agents that are showing, wrapping around the ends; Clear Search in the View menu empties the field.
- **Copy Diagnostics.** Choose Copy Diagnostics from the agent’s context menu or the Agent menu to put a plain-text report on the clipboard. It names the provider, status, windows and reset times, and leaves out sign-in tokens, account labels and notes.
- **Delete.** Choose Delete… (⌘⌫) and confirm. The agent is removed with its latest reading and its usage history. Your sign-in for the tool itself is not affected. There is no undo.

### Custom agents and templates

A custom agent or template tracks a service that Cupo cannot read. Neither reads anything or sends anything: you enter each window, and Cupo keeps its reset schedule. A new custom agent starts with two windows, a 5-hour window and a weekly window, whose usage is not entered yet.

Each window has:

- **Title.** Shown on the card, exactly as you type it. An empty title shows as "Window".
- **Length.** 5 hours, 1 day, 7 days or 30 days, or Custom in whole hours from 1 to 8,760. A monthly window has a **Resets** choice: "On the same day each month", which follows the calendar in UTC and is the default for a new monthly window, or "Every 30 days".
- **Used.** A whole percentage from 0 to 100, for the current period. Changing it records the time of the change. Until a value is entered, the card reads "Not entered yet". When the period of the last value has ended, it reads "Not updated since the last reset". Both states show an em dash in place of a percentage, and count nothing.
- **Next reset.** The next reset time. A window whose reset has never been set shows "Resets — check this date" and no countdown, until you save a percentage or a reset time for it.

Changing the length or the next reset keeps the usage that the window already counts in its current period, so an earlier value never counts again in a period it did not belong to. Save is available once the agent has a name and at least one window.

### Settings

Choose Settings… from the Cupo menu or from the menu bar popover.

- **General.** Refresh every: 1, 2, 5, 10, 15 or 30 minutes (5 by default). Show: the share left or used. Appearance: System, Light or Dark; System follows the Mac. Time format: the system default, a 12-hour clock or a 24-hour clock, with a live example. Open at login: available only when Cupo runs from an app bundle, and it is disabled in demo mode. Show icon in the Dock: when it is off, Cupo lives in the menu bar only. Show the most constrained window on the Dock icon: off by default. Reset All Settings… asks for confirmation, then returns every preference to its default. Agents, usage history and sign-ins are kept, and so are onboarding and the record of the agents already offered.
- **Menu Bar.** Show in the menu bar: Icon only, Most constrained window (the default), or A specific agent. If the chosen agent is paused or deleted, the menu bar shows the most constrained window. Opening this tab never changes the choice.
- **Notifications.** Allow notifications turns notifications on. The line under it explains when macOS has not yet asked for permission, and when macOS has turned notifications off for Cupo. Warn at sets up to three levels from 50% to 99%. Tell me when a window resets and Warn me when a window is on pace to run out are on by default. Send Test Notification is offered only while Cupo’s own switch is on and macOS allows notifications, and not in demo mode.
- **Privacy & Data.** Hide account email addresses is on by default. Export Backup… writes the agents and settings as one JSON file; Import Backup… reads one and, after a confirmation, replaces the current agents and settings; Export Usage History… writes every stored sample as CSV. Backups and exports are disabled in demo mode. Show Data Folder in Finder reveals the data folder. Clear Usage History… removes the saved history of every agent; agents, sign-ins and current readings are not affected. The list of what each agent reads follows the data actions. AI-Rewire, in the same tab, runs the local tool: the daily rebuild, the shared profile, the operating memory and skills. Cupo does not show or save that tool’s output. Demo mode leaves it off.
- **About.** The version, the statement that Cupo is not affiliated with the providers, and the line "Cupo is open source, released under the MIT License." The two links "Source Code" and "Support Development" appear only once their addresses are set in the code.

Notifications are sent when a window reaches one of your levels, naming the highest level it reached; when a window that was at least half used resets to less usage; and when a window is on course to run out before it resets, at most once per window. Nothing is sent for the first reading of an agent. Notifications need Cupo to run from an app bundle and permission from macOS.

### Status, stale data and what to do

Each card explains a status other than OK in a banner, with the provider’s next step where there is one.

- **Needs sign-in** (orange person icon). The sign-in cannot be used. The banner says what to do, for example "Open Claude Code (or run `claude`) to sign in again." Cupo checks again at least 10 minutes after the last attempt, or after your refresh interval if that is longer. Pressing Refresh checks at once.
- **Unavailable** (grey minus icon). The agent cannot give Cupo usage. It is not installed or not signed in on this Mac, it uses only an API key, its plan has no limits, or the provider refuses usage access.
- **Failed** (orange warning icon). A temporary problem: the Mac is offline, a request timed out, the provider had a server error, or it asked Cupo to slow down. After an offline, timeout or server error, Cupo waits one minute after the first failure, two after the second, five after the third, and 15 minutes after each later one. A rate limit waits for the provider’s Retry-After, or two minutes when none is sent. A provider call that has not answered within two minutes is abandoned and shows as Failed.
- **Stale windows.** When a refresh fails after an earlier success, the card keeps the windows of that success, dims them to 60%, hides the forecast, and its subtitle gives the time of the last success. A window whose reset time has passed shows as unused, with the note "Reset since the last reading", until the next successful refresh.
- **Paused.** A paused agent that has never been read says so in place of its windows: "Paused. Turn tracking back on to read this agent."
- **Subtitles.** "Anthropic · Updated 2m ago" marks a live reading. "From the app’s local cache · as of 3h ago" marks Grok Bot’s cache and OpenCode’s database. "Entered by you · 2h ago" marks a custom agent or a template, with the age of the last entry. "Loading…" appears before the first reading.
- **Storage warning.** When Cupo cannot read or save part of its data, a banner at the top of the Overview says what happened, with a Dismiss button. Saved agents that could not be read are listed in it, with a copy of the original file that Cupo kept in the data folder.

### Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘N | Add Agent |
| ⌘1 | Overview |
| ⌥⌘↓ | Next agent |
| ⌥⌘↑ | Previous agent |
| ⌘R | Refresh All |
| ⇧⌘R | Refresh the selected agent |
| ⌘E | Edit |
| ⌘U | Update Usage (for a hand-maintained agent) |
| ⌘D | Duplicate |
| ⌘⌫ | Delete |
| ⌘↩ | Save in the editor or in the Update Usage sheet |
| ⌘[ | Back to the provider gallery, from a new agent’s form |
| ⌘Q | Quit |

## Demo mode and launch arguments

Run demo mode with `.build/debug/Cupo --demo`, or set `CUPO_DEMO=1`. Everything stays in memory, and no login item is changed and no notification is sent.

| Argument | Effect |
| --- | --- |
| `--demo` | Demo mode, as above. |
| `--show overview` | Select the Overview. This is the default. |
| `--show agent:<kind>` | Select the first agent of that kind, for example `agent:codex`. |
| `--show add` | Open the Add Agent sheet. |
| `--show edit:<kind>` | Open the editor for the first agent of that kind. |
| `--show update:<kind>` | Open the Update Usage sheet for the first agent of that kind, when that kind is tracked by hand. |
| `--show welcome` | Show the welcome sheet, with three automatic agents and two templates in demo mode. |
| `--show new-agents` | Show the New Agents Found sheet. In demo mode it offers GitHub Copilot and Windsurf. |
| `--show scan` | Show the Agents on This Mac sheet. |
| `--show settings` or `--show settings:<tab>` | Open Settings in its own window. `<tab>` is `general`, `menubar`, `notifications`, `privacy` or `about`. |
| `--show menubar` | Open the menu bar popover’s contents in a plain window. |
| `--show gallery` or `--show gallery:motion` | Open the component gallery, or only its motion section, for visual checks. |
| `--appearance light` or `dark` | Force the appearance of the whole app. |
| `--window-size <width>x<height>` | Set the main window’s content size, for example `800x560`. |
| `--background` | Never take the focus: the app starts as an accessory, and its windows stay behind other applications’ windows. |
| `--motion on` or `off` | Whether the app allows motion. `off` shows every view in its final state at once. The default is on. |
| `--data-dir <path>` | Keep the data in this folder instead of the default one. Ignored in demo mode. |
| `--soak <seconds>`, `--ui-selftest`, `--selftest-report <path>` | Debug builds only. See `docs/ARCHITECTURE.md`. |

The kinds in `agent:`, `edit:` and `update:` are `claudeCode`, `codex`, `antigravity`, `geminiApp`, `geminiCLI`, `grokBuild`, `grokBot`, `openCode`, `gitHubCopilot` and `manual`. An unknown option or a malformed value is reported on standard error and ignored, and the app still starts.

Two copies of Cupo must not share one data folder. A copy that starts while another copy holds the folder reads and writes nothing and shows a storage message until it is restarted after the other copy has quit. For visual checks, `Scripts/dev/snapshot.sh <output prefix> [arguments]` launches the debug build in background mode, saves a PNG of each of its windows and quits the instance it started. It refuses to run without `--demo`. The development rules are in `docs/CONTRIBUTING.md`.

## Project status and roadmap

- The macOS Swift app (`Sources/`) and the cross-platform Rust + Tauri v2 desktop shell (`desktop/`, targeting Linux Hyprland/Omarchy/CachyOS, FreeBSD/Daemonarchy, and Windows 11) are built from source; version 1.0.0 is not yet released.
- All 30 schema-1 declarative provider definitions are implemented and conformance-tested in Rust (`desktop/crates/cupo-providers`), and Swift coverage continues per [ROADMAP.md](ROADMAP.md); no experimental definition is marked verified against live vendor accounts yet.
- CI (`ci.yml` on `macos-26`, `desktop-ci.yml` on `ubuntu-latest`, `windows-latest`, Arch `PKGBUILD` validation, and FreeBSD/Daemonarchy certification + cross-check) and secret/lint scanning (`security.yml`) run in `.github/workflows/`. Contributors can run macOS checks locally with `Scripts/ci-local.sh`, Hyprland certification with `desktop/scripts/certify-hyprland.sh --require-probe`, and FreeBSD/Daemonarchy certification with `sh desktop/scripts/certify-freebsd-daemonarchy.sh --require-probe`.

## Contributing

Read [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) before you change code. It covers the toolchain, the secrets rules, the tests and the definition of done. The reference documents are [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/PROVIDERS.md](docs/PROVIDERS.md) and [docs/DESIGN.md](docs/DESIGN.md). To add a service as a provider definition, follow [docs/PROVIDERS-CONTRIBUTING.md](docs/PROVIDERS-CONTRIBUTING.md).

Report a bug or ask for a service with the issue forms in `.github/ISSUE_TEMPLATE`, and leave every secret out. Report a security problem privately, as [SECURITY.md](SECURITY.md) describes. Everyone who takes part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Commercial Support, Team Licensing & Sponsoring

Cupo follows a transparent **MIT open-core** model: **Cupo Core is 100% MIT open source**, zero-telemetry, and buildable from source across **macOS (Swift), Windows 11, Linux (Hyprland / Omarchy / CachyOS), and FreeBSD / Daemonarchy**. Maintained by **Daniel G. Cosenza** (IT Professional • SysAdmin • SRE • DevSecOps • Containers • Geek • Retro Gamer) at [FNX Labs](https://www.fnxlabs.net.ar/).

Support ongoing development directly:

- **Ko-fi (PayPal / Card):** [ko-fi.com/dgcosenza](https://ko-fi.com/dgcosenza) (one-time tips or monthly support)
- **Crypto (BNB Smart Chain - BEP20 only):** `USDC, USDT, BTC (BTCB), ADA` to `0x4B8b80F6718B3Fdf7a20B3F7884701877093EC51` (BNB Smart Chain (BEP20) only. Need a native BTC or native ADA address? Request via [support@fnxlabs.net.ar](mailto:support@fnxlabs.net.ar).)
- **Support overview:** [fnxlabs.net.ar/#support](https://www.fnxlabs.net.ar/#support)

Teams and organizations that want turnkey delivery or dedicated engineering can engage **FNX Labs** (**100% async by email, no calls**, [fnxlabs.net.ar/#services](https://www.fnxlabs.net.ar/#services) · [support@fnxlabs.net.ar](mailto:support@fnxlabs.net.ar)) for:

- **Custom enterprise provider integrations** (internal LLM gateways, self-hosted inference proxies, and private billing APIs).
- **Signed, notarized, and managed enterprise deployments** with priority builds across macOS, Windows 11, Linux, and FreeBSD.
- **Commercial support SLAs, team licensing inquiries, and direct project sponsorship** via [FNX Labs Support](https://www.fnxlabs.net.ar/#support) or [support@fnxlabs.net.ar](mailto:support@fnxlabs.net.ar).

For full sponsorship, community contribution, and help channels, see [SUPPORT.md](SUPPORT.md) and the maintainer’s technical engineering site at [danielcosenza.com](https://danielcosenza.com/).

## License

Cupo is released under the MIT License. See [LICENSE](LICENSE).

## Limitations and troubleshooting

- **Gemini CLI without a plan.** "This Google account has no active Gemini CLI plan" or "Gemini CLI has no project for this account" means the account has not finished setup. Run `gemini` once to finish it, then refresh. Cupo never runs onboarding itself. If Gemini CLI is set up for an API key or Vertex AI, the agent is unavailable, because that setup has no account quota.
- **GitHub Copilot.** "The GitHub CLI is not installed on this Mac." means that `gh` cannot be found in the folders that Cupo searches. Install it, or set the path of the `gh` executable in the agent’s Data Source. When GitHub reports no sign-in, run `gh auth login`, then refresh.
- **Grok Bot freshness.** Cupo makes no request to Grok, so its reading is only as fresh as the Grok Bot app’s last write to the cache. If there is no reading, open Grok Bot once.
- **OpenCode.** "OpenCode has not stored any sessions on this Mac." means that its database does not exist in the default place. Run `opencode` once. A database elsewhere is read when its path is set in the agent’s Data Source. "The saved key was rejected." means that OpenRouter refused the key that OpenCode runs with. A "Free-model limit" fact is the newest "Rate limit exceeded" line in OpenCode’s log within the last day.
- **Token figures.** They count only the sessions recorded on this Mac. A count that is not ready within 20 seconds shows the window without its figures. The count goes on in the background, and the figures are written into the window as soon as it finishes, without waiting for the next refresh.
- **Antigravity needs the `agy` CLI.** Cupo searches a fixed set of folders for `agy` and does not use your shell’s PATH, which a GUI app does not inherit. A tool installed elsewhere needs its path set in the agent’s settings: the Antigravity CLI, Codex executable, Gemini executable, Grok executable, Claude executable or GitHub CLI. The searched folders are `/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, `~/bin`, `~/.grok/bin`, `~/.npm-global/bin`, `~/.bun/bin`, `~/.volta/bin`, `~/.cargo/bin`, `~/Library/pnpm`, the newest `~/.nvm/versions/node/*/bin`, `/opt/local/bin`, `/usr/bin`, `/bin`, `/usr/sbin` and `/sbin`.
- **Sessions only the official tool can renew.** Claude Code, Codex and Grok Build sessions are renewed by their own tools. When the tool itself is signed out, or the session has been revoked, the agent shows needs sign-in until you sign in with that tool. Antigravity behaves the same way.
- **Keychain.** "The keychain item could not be read. Unlock your keychain and try again." appears when the item cannot be read, including when a keychain prompt is not answered within ten seconds. Unlock the keychain, answer any prompt, then refresh.
- **A tool that cannot reach a file.** A command-line tool started by Cupo cannot read or change files in the protected folders, except the paths that Cupo passes to it: its executable, the absolute paths in its arguments, and the destination of a link in your home folder. A sign-in that such a tool needs, kept in a protected folder, must therefore be reached through one of those paths, or be moved out of the protected folders.
- **Unreadable data files.** A file that Cupo cannot decode at all is moved to `<name>.corrupt-<unix seconds>`. If `accounts.json` is affected this way, Cupo starts as on a first launch: the welcome sheet offers the agents it detects, and it adds none until you choose. An agent that cannot be decoded, such as one written by a newer version of Cupo, is left out while the other agents are read, and the original file is kept as a `.corrupt-<unix seconds>` copy. The warning banner on the Overview says how many entries were left out.
- **No notifications.** Check that Cupo runs from an app bundle, that Allow notifications is on in Cupo, and that System Settings › Notifications allows Cupo. Nothing is sent for the first reading of an agent.
- **Logs.** Cupo writes its error messages to the system log. In Console, filter by the subsystem `net.fnxlabs.cupo`. The categories are `persistence`, `notifications`, `process` and `token-ledger`.
- **Persistent local signing & Full Disk Access (Gemini).** Local builds via `Scripts/bundle.sh` / `Scripts/install.sh` are signed with a persistent certificate (`Cupo Local Signing`, created once in `~/Library/Keychains/cupo-signing.keychain-db` by `Scripts/setup-signing.sh`, or your Apple Developer certificate when present). Because the Designated Requirement stays identical across every rebuild (`identifier "net.fnxlabs.cupo" and certificate root = H"..."`), macOS Full Disk Access (needed on macOS to read Chrome’s cookies for Gemini’s Usage page), Keychain ACLs, Notifications, and Login Items remain valid after updates. If upgrading from an older ad-hoc build, remove Cupo (`−`) and re-add `/Applications/Cupo.app` (`+`) once in *System Settings › Privacy & Security › Full Disk Access* (Cupo’s status banner offers a one-click **Open Full Disk Access…** button); future rebuilds will not require re-approval. Headless CI builds still sign ad hoc (`CUPO_CODESIGN_IDENTITY=-`).

## Uninstalling

1. If Open at login was on, switch it off in Settings › General, or remove Cupo under System Settings › General › Login Items. Do this before deleting the app.
2. Quit Cupo from its menu bar item.
3. Delete `Cupo.app` from `/Applications` or `~/Applications`.
4. Delete `~/Library/Application Support/Cupo`, or the folder that you set with `CUPO_DATA_DIR` or `--data-dir`.

Cupo stores nothing in the keychain and writes nothing to another tool’s folders, so there is nothing else to remove. Its notification permission can be removed under System Settings › Notifications.
