# Changelog

All notable changes to Cupo are recorded in this file. The format follows [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

This unreleased section describes the source tree as it is now. The macOS app needs macOS 26 or later and is built from source. Its bundle is signed ad hoc, not with a developer identity. The usage endpoints that the app reads are the providers’ own, undocumented interfaces, so a change on their side can stop a reading until Cupo is updated. Cupo is a macOS app only. Helper tools are confined on macOS. See [ROADMAP.md](ROADMAP.md).

### Added

- Discovery that asks before it adds anything. On first launch the welcome sheet lists the agents found on this Mac, in two groups, "Read automatically" and "Tracked by hand", and the user chooses which ones to track. After an update, "New Agents Found" asks once about the agents that were not offered before. "Scan for Agents…" in the File menu, and "Scan This Mac" in Add Agent, list the agents that have no account yet.
- GitHub Copilot, read automatically through the GitHub CLI (`gh`): the monthly allowances for premium requests, chat messages and completions that the plan limits.
- OpenRouter, read automatically from an API key in the macOS keychain: the key’s spending limit as a window and the account’s credit as a fact.
- DeepSeek, read automatically from an API key in the macOS keychain: the account balance as facts.
- Moonshot AI and SiliconFlow, read automatically as experimental providers: each reads an API key from the macOS keychain and shows balance facts from the provider’s documented API, with attention when the available balance is not positive (Moonshot) or the account status is not normal (SiliconFlow).
- Ten agent templates that are tracked by hand: Cursor, Windsurf, ChatGPT, Qwen Code, Perplexity, Kiro, Augment Code, Factory Droid, Groq and Mistral. Add Agent has a search field and the groups "Read automatically", "Tracked by hand" and "Custom Agent".
- Monthly windows that reset on the same day each month, or every 30 days.
- A "Tokens on this Mac" block in the window detail, with the input, output, written to cache and re-read from cache counts.
- Token counts that finish by themselves. A background catch-up counts a first backlog of session logs without waiting for several refreshes.
- Overview with one card per agent, a gauge or row for each usage window, the share left or used, the time until the reset and a forecast. Three summary tiles show the enabled agents, the agents that need attention and the next reset.
- Agent detail with a gauge for each window, a chart of the current period against an even-pace line, the provider’s facts and your own notes.
- Token counts for Claude Code and Codex, taken from the session logs on this Mac.
- OpenCode: the models of this week, the newest free-model rate-limit failure from its log, and, with an OpenRouter key, the account’s credit, shown as facts.
- Forecasts, a menu bar item, notifications for warning levels, resets and pace warnings, and an optional Dock badge.
- Hand-entered windows for the custom agent and the Gemini app, with an Update Usage sheet.
- Agent management: add, edit, pause, duplicate, reorder and delete.
- A search field in the sidebar that filters agents by name, provider or vendor without regard to case or accents, and Next Agent (⌥⌘↓) and Previous Agent (⌥⌘↑) commands that visit only the agents the search shows.
- Sort Agents by Name in the View menu puts the agent list in the order of your language, keeping the relative order of agents with the same name.
- An Appearance choice in Settings › General: System, Light or Dark, applied to every window as soon as it is chosen and restored at launch.
- Reset All Settings… in Settings › General returns every preference to its default after a confirmation. Agents, usage history and sign-ins are kept, and so are onboarding and the record of the agents already offered.
- Export Backup… and Import Backup… in Settings › Privacy & Data. The backup is one readable, versioned JSON document with the agents and settings; it holds no sign-in token and no usage history. Restoring asks for confirmation and clears the current usage readings.
- Export Usage History… in Settings › Privacy & Data writes every stored sample as a CSV file with the agent, provider, window, used percentage, sample time and reset time.
- Copy Diagnostics, in an agent’s context menu and in the Agent menu, copies a plain-text report of the provider, status, windows and reset times. It never includes a sign-in token, an account label or a note.
- A macOS sandbox for each command-line tool that Cupo starts. It refuses to read or change the personal folders named in the README.
- Demo mode, with synthetic agents only. It reads no provider file, runs no tool, makes no request and sends no notification.
- `cupo-probe`, a command-line diagnostic with a text report, `--json`, `--tokens` and `--scan`.
- Nine declarative API-key providers read by the app as experimental providers through a production schema-1 `DeclarativeProvider`: Synthetic, DeepInfra, StepFun, Resemble AI, Vercel AI Gateway, Z.AI, Hyperbolic, xAI prepaid credit and Novita AI balance. Each reads an API key from the macOS keychain, makes the definition’s HTTPS request(s) through `ProviderEnvironment`, and is discovered only when its keychain item exists.
- Thirty provider definitions in `providers/definitions/`, each with conformance cases and the status `experimental`. Nine are read by the app as experimental declarative providers; the remaining definitions have conformance cases but no app provider reads them yet.
- An About line that says Cupo is open source, released under the MIT License, and two optional links, "Source Code" and "Support Development", which appear once their addresses are set.
- Launch options `--show scan`, `--background` and `--motion on|off`. `--soak <seconds>` exists in debug builds only.
- Observability: `CupoLog` facade over `os.Logger` with categories `refresh`, `provider`, `storage`, `ui` and `process`, plus `OSSignposter` intervals around a refresh pass and each provider read. `ProviderError.caseName` exposes the case name without its message.
- A local data folder, `~/Library/Application Support/Cupo` by default, with mode 0700 for the folder and 0600 for its files. A file that cannot be decoded is renamed, never deleted or overwritten.
- CI, secret-scanning and release workflows in `.github/workflows/`, with `Scripts/lint.sh` and `Scripts/ci-local.sh` for the same checks before a push. The workflows are configured but have not run on GitHub yet.
- A security audit in `docs/SECURITY-AUDIT.md`: the threat model, each control with the code and the test that proves it, and the risks that remain.

### Changed

- A window’s headline numeral is green while the remaining display mode shows a share left, and red at 0% left. The used display mode keeps the primary colour.
- A window’s ring or bar draws the share left in the remaining display mode, in green, so its arc follows the percentage: 100% left fills the ring, and 20% left fills a fifth of it. At 0% left the ring is empty and red. The used display mode and the severity colours are unchanged.
- Antigravity’s grouped windows are drawn as the same gauges as every other agent, under their group headings, instead of a list of bars.
- The “Need attention” tile opens a sheet that names each account and window behind the count, with a plain-word reason such as “Needs sign-in”, “Could not update” or “91% used”. Choosing a row selects that agent and closes the sheet. `SummaryTilesLayout` gives the three Overview tiles the same width and the height of the tallest, so the three cards line up. Each row is keyed by the agent’s identifier, so two agents with the same name are both listed.
- OpenCode: the OpenRouter windows — free requests and budget — appear only when OpenCode used one of OpenRouter’s models today. A saved key alone no longer adds them.
- Reset times are rounded to the nearest minute. Every clock time and every countdown is computed from the rounded instant, so they agree.
- The token figure of a window is the count of fresh input, output and cache-write tokens. Cache reads are shown only in the breakdown of the window detail.
- A window whose reset is unknown shows no countdown and no clock time. A hand-maintained window that nobody has set a reset for has no reset time until the user sets one.
- Codex and Antigravity: a 5-hour or weekly window that has not started reports no reset time, with the note "Starts with your next request", as Claude Code’s unstarted window does.
- Claude Code: the provider’s own list of limits decides the windows when the list is present. The weekly usage by product is shown as a fact.
- Token counts take the largest count of each request, so a request that a log splits across reads is counted once. The ledger is saved at most every ten minutes, when a backlog completes, and when the app quits.
- The refresh scheduler sleeps with a tolerance, so macOS can coalesce its timer, and it does not run while no agent is enabled. Provider reads wait in a first-in, first-out queue behind three read slots.
- The app adds no agent by itself. Every agent that discovery finds is offered first.
- Grok Build shows xAI’s official Grok mark — the G of the Grok icon, crossed by its long slash — drawn as a vector from the artwork grok.com publishes, in place of a generic symbol.
- The Overview arranges the agent cards in a grid of even rows: every card of a row is as tall as the tallest card of that row, so the rows line up. The Antigravity card is the one exception: it is twice as tall as the others, so it spans two rows, and the cards beside it fill its height.
- Performance: the history chart reuses one date formatter per axis pattern, clock format and time zone instead of building a new one per label, and the declarative interpreters reuse one number formatter instead of building a new one per value. Background refreshes and the launch load hold no strong reference to the model in the task that they keep.
- The source is checked against complete Swift concurrency diagnostics. The core and provider targets are clean, and the remaining interface warnings are recorded in `docs/CONCURRENCY.md` as the plan for a future Swift 6 language mode. Detection of DeepSeek and OpenRouter drops an unreachable keychain error path.
- The interface is now clean under complete Swift concurrency checking: the Equatable view helpers and the formatter caches are main-actor isolated, so the last remaining strict-concurrency warnings are gone. Switching the Swift language mode to Swift 6 stays a separate change.
- The API-key providers (OpenRouter, DeepSeek, Moonshot AI and SiliconFlow) now use one keychain service-name scheme, `Cupo <Display name> API key`, and one shared money formatter that puts the sign before the currency symbol (for example `-$5.00`).
- Security hardening: HTTP requests now require HTTPS; credential-shaped values are masked in provider errors, Copy Diagnostics and `cupo-probe` reports; documents, the temporary files of atomic writes and exported files are owner-only; and helper tools receive only an allow-list of environment variables.
- Declarative providers: definition parsing rejects `{{secret}}` outside header values; setting values are percent-encoded and the resolved host must match the template host; self-hosted base URLs require HTTPS and reject user info, query and fragment; redirects are not followed; and helper CLIs receive proxy, TLS CA and XDG environment variables while secrets and dynamic-loader variables stay excluded.
- Money amounts that round to zero now render as `$0.00` instead of `-$0.00`.

### Removed

- The `cupo` command line and the `cupo tui` terminal interface, with the whole Rust workspace under `rust/`. Cupo is a macOS app only.
- Non-macOS packaging: the Arch PKGBUILD, the FreeBSD port and the Homebrew formula under `packaging/`, and `docs/HYPRLAND-PANEL.md`.

### Fixed

- Refresh resilience: transient provider failures back off exponentially with full jitter (capped at 30 minutes), `Retry-After` is honoured from 429 and 503 responses including HTTP-date values, and a per-provider circuit breaker skips reads while a provider keeps failing without consuming read slots. Failed agent status shows the next attempt time. Wake refreshes are coalesced, and forecast/date math guards avoid division-by-zero and non-finite date arithmetic.
- Restoring a backup is all-or-nothing: the new agents, settings and empty readings are written before the app changes, a failed write rolls the files back, and a run that could not read its current agents or settings refuses to restore instead of replacing what it never saw. Restoring keeps history only for an agent with the same identifier, provider, settings and manual windows, and clears the rest.
- Changing an agent’s provider, settings or manual windows clears its old reading and history before the new refresh, so numbers from the old configuration never appear under the new one.
- The token ledger still applies its retention to the in-memory copy when the saved ledger cannot be read, and a backlog belongs to the account that has it instead of to the whole ledger. A log truncated and regrown to the same length is counted again, and a provider’s Retry-After is a floor for the next attempt even when a window reset would pull it forward.
- CLI renewals of one rotating sign-in are serialized, so a refresh, a connection check and a restore cannot run two Claude Code, Codex or Grok Build renewals against the same credential at once and sign the person out.
- Usage history that could not be written is retried with the next append instead of being lost. Export Usage History reads uncached history off the main thread and reports an unreadable agent instead of silently exporting an incomplete file.
- A history file that is compacted lazily reports its load notices when it is read, not only during launch. Appending to an existing history file restores its owner-only mode, and a quarantined copy with the wrong mode is repaired before it is reused.
- A quit saves the final state before a late refresh answer can write a snapshot, and cancels the refreshes and catch-up counts it knows about.
- Very long hand-entered periods keep their schedule without date arithmetic overflowing, and an unusable anchor starts a fresh period instead of producing an invalid reset.
- The editor shows “—” for a window with no current reading instead of 0%, the demo never asks for notification permission, and the File and Agent commands open the main window before acting.
- Warning levels can be edited at their current value, the Reset All Settings confirmation names what is kept, and the sidebar explains that reordering waits until the search is cleared.
- The three Overview summary tiles share a width and the height of the tallest, and “Need attention” is a real button when it has a count.
- Hardened the OpenRouter and DeepSeek providers: usage fractions are clamped to 0...1, missing or invalid limits produce no window, and no request header or error message carries the API key.
