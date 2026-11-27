# Architecture

This is the reference for the structure of Cupo as it is built: its targets, the shared contract, the rules of each component and the reasons behind the less obvious choices. The exact requests, responses and messages of each provider, and the formats of the token logs, are in `PROVIDERS.md`. The interface is specified in `DESIGN.md`. Development rules are in `CONTRIBUTING.md`.

## 1. Targets and dependencies

| Target | Kind | Depends on | Contents |
| --- | --- | --- | --- |
| `CupoCore` | library | — | Contract types and protocols, infrastructure, persistence, the refresh engine, the token ledger and presentation logic. It does not import SwiftUI. |
| `CupoProviders` | library | `CupoCore` | One `UsageProvider` per agent, the hand-maintained provider, the registry of live providers, the token-log readers and the diagnostics behind `cupo-probe`. |
| `CupoUI` | library | `CupoCore` | SwiftUI views, the design system, the motion tokens, the launch options and the app services. It never imports `CupoProviders`. |
| `Cupo` | executable (product `Cupo`) | `CupoCore`, `CupoProviders`, `CupoUI` | The entry point, the scenes, the model factory and the demo environment. |
| `cupo-probe` | executable | `CupoCore`, `CupoProviders` | A command-line diagnostic that runs every provider against this Mac and prints the result, and counts the tokens in the session logs. |
| `CupoTestSupport` | library | `CupoCore` | Fakes for HTTP, files, the keychain, processes and the clock. Used only by the test targets. |
| `CupoCoreTests` | test | `CupoCore`, `CupoTestSupport` | Swift Testing suites for the core. |
| `CupoProvidersTests` | test | `CupoCore`, `CupoProviders`, `CupoTestSupport` | Suites for each provider, the token-log readers and the diagnostics. |
| `CupoUITests` | test | `CupoCore`, `CupoUI`, `CupoTestSupport` | Suites for the presentation rules and the view models that the views use. |

```
Cupo ─────────► CupoUI ───────────────► CupoCore
  └───────────► CupoProviders ─────────► CupoCore
cupo-probe ───► CupoProviders ─────────►  ▲
CupoTestSupport ───────────────────────► CupoCore
```

Only the app, the probe and the provider tests import `CupoProviders`. The app passes the live providers to the model, so the interface never depends on a provider.

Source folders:

| Folder | Contents |
| --- | --- |
| `Sources/CupoCore/Contract/` | The shared models, snapshots, tokens, environment, provider protocol and catalog, settings and storage protocol. |
| `Sources/CupoCore/Infrastructure/` | The live HTTP client, file access, keychain access, the process runner with its helper confinement, the tool search path, and the JSON and date parsers. |
| `Sources/CupoCore/Persistence/` | The documents in the data folder: the JSON files, the usage history log, the token ledger document and the folder lock. |
| `Sources/CupoCore/Engine/` | `AppModel` and its extensions, the refresh schedule, snapshot reduction, history recording, notification planning, the token ledger and account operations. |
| `Sources/CupoCore/Presentation/` | Formatting, severity, forecasts, window ranking, token estimates, the menu bar and Overview summaries, the standard windows and the demo data. |
| `Sources/CupoProviders/<Name>/` | One folder per built-in agent. `Manual/` is the hand-maintained provider, `GeminiApp/` the Gemini app and `Diagnostics/` the probe. |
| `Sources/CupoTestSupport/` | The fakes shared by the test targets. |
| `Sources/CupoUI/` | `App/`, `Dashboard/`, `Detail/`, `Editor/`, `MenuBar/`, `Settings/`, `Onboarding/`, `Usage/`, `Services/`, `Components/`, `Theme/`, `Motion/` and `SelfTest/` (debug builds only). |
| `Sources/Cupo/`, `Sources/cupo-probe/` | The entry points of the app and of the probe. |
| `Tests/` | The test suites, in folders that follow the sources. |
| `Resources/` | `Info.plist`, `AppIcon.icns` and `en.lproj/`. |
| `Scripts/` | The build, test, bundle and install scripts, the toolchain settings, and `dev/` for the snapshot and self-test tools. |
| `docs/` | The reference documents, `images/` and `fixtures/`, the sanitized provider responses from which the test fixtures are copied. |

## 2. The contract

`Sources/CupoCore/Contract/` holds the types that every target shares. Read these files first; they are short, and they are the source of truth for the names used everywhere else.

- `Models.swift`: `ProviderKind`, `WindowKind`, `ReadingState`, `QuotaWindow`, `UsageFact`, `ManualWindow`, `AgentAccount`.
- `Snapshots.swift`: `SnapshotSource`, `ProviderReading`, `ProviderError`, `SnapshotStatus`, `UsageSnapshot`, `HistoryPoint`, `DetectionResult`.
- `Tokens.swift`: `TokenTally`, `TokenSample`, `TokenLogReader`, `TokenLogRegistry`.
- `Environment.swift`: `HTTPRequest`, `HTTPResponse`, `HTTPClient`, `FileAccess`, `KeychainAccess`, `ProcessOutput`, `ProcessRunner`, `ProviderEnvironment`.
- `Provider.swift`: `UsageProvider`, `ProviderRegistry`, `UsageNotificationEvent`.
- `ProviderCatalog.swift`: `ProviderSettingField`, `ProviderDescriptor`, `ProviderSettingKey`, `ProviderCatalog`.
- `Settings.swift`: `UsageDisplayMode`, `AppAppearance`, `MenuBarStyle`, `ClockFormat`, `AppSettings`, `NotificationLedger`.
- `Storage.swift`: `AppStorage`, `InMemoryAppStorage`.

### Models

- `ProviderKind` has twenty-three cases, in this order: `claudeCode`, `codex`, `antigravity`, `geminiApp`, `geminiCLI`, `grokBuild`, `grokBot`, `openCode`, `gitHubCopilot`, `openRouter`, `deepSeek`, `moonshot`, `siliconFlow`, `synthetic`, `deepInfra`, `stepFun`, `resembleAI`, `vercelAIGateway`, `zai`, `hyperbolic`, `xaiPrepaidBalance`, `novita` and `manual`. The raw value is the identifier used by `--show`, the saved accounts and `cupo-probe`. `manual` is the custom agent. The nine cases from `synthetic` through `novita` are experimental declarative API-key providers read by the production schema-1 `DeclarativeProvider`.
- `WindowKind` orders windows by `sortRank` (five-hour, daily, weekly, monthly, custom). `nominalDuration` gives the standard length of each kind, and `custom` has none.
- `ReadingState` says what is known about a window’s usage right now: `current` (the reading belongs to the window’s current period), `missing` (no usage has been read or entered yet) or `outdated` (the last reading belongs to an earlier period). For `missing` and `outdated`, `usedFraction` is 0 and means unknown, never "nothing used".
- `QuotaWindow` is one usage window: `id` (stable within the account), `kind`, `title`, an optional `group`, `usedFraction`, `resetsAt`, `duration`, `isDisabled`, the token figures `tokensUsed` (the fresh count), `tokenBreakdown` (the four counts), `estimatedTokensLeft` and `tokensLeftIsExact`, `reading` (default `current`) and `note`.
  - `usedFraction` is the share **used**, clamped to `0...1`, including when the value is decoded from a file. A provider that reports the share left converts it with `1 - remaining`.
  - `resetsAt == nil` means either that the reset time is unknown or that the window has not started. The provider sets `note` to say which.
  - `hasCurrentReading` is `reading == .current`. Everything that ranks, summarizes, forecasts, colours by severity, records history, counts tokens or notifies ignores a window that is not current, as it ignores a disabled one (`WindowRanking.reportsUsage`, which is "not disabled and current").
  - `projected(at:)` turns a window whose reset time has passed into an empty window with no reset time. A window with a current reading becomes `outdated` with the note "Reset since the last reading"; a window that had no current reading keeps its state and note and only loses its reset time. The UI always displays projected windows.
  - `startsAt` is `resetsAt - duration` when both are known.
  - `tokensLeftIsExact` is `true` only for the remainder of a token budget that the user set. The interface then shows the figure without "≈".
- `UsageFact` is a labelled extra value shown on the agent’s detail, such as the number of limit resets available.
- `ManualWindow` is one hand-entered window of a hand-maintained agent (the custom agent, the Gemini app and the templates). It recurs every `periodSeconds` from `anchor`, which may be in the past or the future. When `followsCalendarMonth` is set, it recurs on the day and at the time of its anchor, in UTC, in every calendar month instead. The period is at least 60 seconds, and a non-finite value becomes 60. `usedPercent` is clamped to `0...100`. `usedUpdatedAt` says when the percentage was entered; it is `ManualWindow.neverEntered` until the user enters a value. `scheduleIsPlaceholder` marks a reset schedule that nobody has set: `knownNextReset(after:)` is then `nil`, and the window has no reset time to show.
  - `nextReset(after:)` and `periodStart(at:)` give the schedule. `reading(at:)` returns `missing` until a value is entered, `current` while the value belongs to the current period, and `outdated` once a reset has passed since it was entered. `currentUsedPercent(at:)` is the percentage that counts at a time, and zero otherwise.
- `AgentTemplate` (`AgentTemplates.swift`) describes a well-known tool that Cupo recognizes on this Mac and tracks by hand: its identifier, its vendor, the application bundles, command-line tools and home folders that reveal it, its `TemplateWindow`s, its plan note and its usage page. `AgentTemplateCatalog.all` lists the eight templates. An account made from a template is a `manual` account whose `templateID` setting names the template; `AccountFactory.makeAccount(template:existing:now:)` builds it, with every window's schedule marked as a placeholder.
- `AgentAccount` is an agent the user tracks: `id`, `name`, `provider`, optional `symbolName` and `tintHex` overrides, `isEnabled`, `notes`, the provider-specific `settings`, `manualWindows`, `createdAt` and `sortIndex`.
  - `setting(_:)` returns the trimmed value of a setting, or `nil` when the value is missing or blank, so the provider default applies.
  - Decoding is tolerant: a field added in a later version falls back to its default.

### Snapshots and readings

- `SnapshotSource` says where a reading came from: `liveAPI` (the provider’s own endpoint), `cliBridge` (the provider’s command-line tool), `localCache` (a file that the provider’s app or tool keeps on this Mac, such as Grok Bot’s cache or OpenCode’s database), `manual` (entered by the user) or `demo`.
- A provider returns a `ProviderReading`, which holds the windows, the plan, the account label, the facts, the source and, for a cache, the time the data was taken. A provider never builds a `UsageSnapshot`; the engine does.
- `ProviderError` is the only failure a provider may throw. Its six cases are `notInstalled`, `needsAuthentication`, `unavailable`, `rateLimited(retryAfter:)`, `network` and `invalidResponse`. Each carries a plain English sentence that contains no secret. `isTransient` is `true` for `network` and `rateLimited`.
- `SnapshotStatus` is the outcome of the last attempt: `ok`, `needsAuthentication`, `unavailable` or `failed`. The status maps the error: `notInstalled` and `unavailable` become `unavailable`, `needsAuthentication` stays itself, and `rateLimited`, `network` and `invalidResponse` become `failed`.
- `UsageSnapshot` is everything known about one account: when the last attempt finished (`fetchedAt`), when the windows were last obtained (`lastSuccessAt`), the provider’s data time (`dataAsOf`), the status, the source, the plan, the account label, the windows and the facts. `effectiveDataDate` is `dataAsOf` when present and `lastSuccessAt` otherwise.
- `HistoryPoint` is one sample of a window: its id, the time, the clamped `usedFraction` and the reset time at that moment.
- `DetectionResult` says whether an agent is set up on this Mac, with one short sentence.

Key semantics that are easy to get wrong:

- On failure the engine keeps the windows of the last success and changes only `status` and `fetchedAt`, so the interface can show stale numbers beside the error.
- A provider never refreshes a session that another tool owns. The one exception is the Gemini CLI access token, which is renewed in memory and never written.
- `HTTPResponse.retryAfter` reads the `retry-after` header as seconds. A value that is not finite, is negative or is longer than a week is ignored.

### Tokens

`Tokens.swift` holds the types of the token counts. Its doc comment states the purpose: Cupo counts, per usage window, the tokens that the agents’ session logs on this Mac record, and it does so locally and read-only.

- `TokenTally` holds four counts: `input` (processed fresh), `output`, `cacheRead` (served from a prompt cache) and `cacheWrite` (written to a prompt cache). Its `total` is the sum of the four, and every count is held at zero or above.
- `TokenSample` is what one log line reports: a timestamp, a tally and an optional identifier. The identifier says which request the line belongs to, so that a request that a log mentions on several lines is counted once.
- `TokenLogReader` knows where one kind of agent keeps its session logs (`logFiles(for:modifiedSince:in:)`) and how to read one line (`sample(fromLine:)`). Implementations are stateless, and they never return or keep a line’s content. `TokenLogRegistry` holds the readers by kind.

### Environment and capabilities

Providers reach the outside world only through `ProviderEnvironment`:

- `http` (`HTTPClient`): one `send` for any request. It returns the response for any status and throws `ProviderError.network` only for transport failures.
- `files` (`FileAccess`): reads, existence checks, directory listings, modification dates, symbolic-link resolution, file sizes and bounded reads (`read(from:offset:maxLength:)`), which let a caller follow a large, growing log without reading all of it.
- `keychain` (`KeychainAccess`): one lookup of a generic-password secret, `nil` when the item does not exist.
- `processes` (`ProcessRunner`): `locate` finds a tool by name, `run` runs a tool to completion, and `converse` holds a line-oriented conversation with a long-lived tool.
- `homeDirectory`, `now` (the clock) and `userAgent` (`Cupo/1.0 (macOS; personal usage monitor)`, sent on every request).
- `expandingTilde(_:)` resolves a leading `~` against `homeDirectory`, and `home(_:)` builds a path under it.

Every live implementation is behind one of these protocols, so every provider runs against fakes in tests.

### Providers and the catalog

- `UsageProvider` has two methods. `detect(in:)` is offline and cheap: it checks that a file, a folder or a keychain item exists and never makes a request. `fetchUsage(for:in:)` returns the account’s reading. It throws `ProviderError`, or `CancellationError` when its task was cancelled.
- `ProviderRegistry` maps each kind to its provider and lists the registered kinds in `ProviderKind` order.
- `ProviderDescriptor` describes an agent for the interface: its name, vendor, summary, window summary, fallback symbol, tint, application bundle identifiers, data-source note, sign-in hint, usage page, settings fields, the note on how its windows behave (`windowsNote`) and whether it is tracked by hand (`isManuallyTracked`). `ProviderCatalog.all` lists the descriptors in gallery order: Claude Code, Codex, Antigravity, Gemini, Gemini CLI, Grok Build, Grok Bot, OpenCode, GitHub Copilot, Moonshot AI, SiliconFlow and the custom agent.
- `ProviderSettingField` is one override a user may edit under "Data Source": its key in `AgentAccount.settings`, label, placeholder and help. The editable keys are in `ProviderSettingKey`: `homePath`, `cliPath`, `keychainService`, `credentialsPath`, `supportPath`, `databasePath`, `keysFilePath`, `dailyTokenBudget` and `weeklyTokenBudget`. The interface renders every field of a descriptor the same way.
- `UsageNotificationEvent` is a notification that the engine plans: a threshold crossed, with the highest threshold reached (`thresholdCrossed`), a window reset (`windowReset`) or a pace warning, which gives the time at which the window runs out at its recent pace (`paceWarning`). Its `id` is stable for one window period, so the same event is never delivered twice.

### Settings

`AppSettings` holds the user’s preferences. Every key decodes with a default, so a file written by an older version still loads.

| Setting | Default | Notes |
| --- | --- | --- |
| `refreshIntervalSeconds` | 300 | One of 60, 120, 300, 600, 900 or 1800. `effectiveRefreshInterval` clamps the value to that range. |
| `displayMode` | `remaining` | `remaining` shows the share left; `used` shows the share used. |
| `appearance` | `system` | `system`, `light` or `dark`. The app applies it to every window; `system` clears the override. |
| `clockFormat` | `system` | `system`, `twelveHour` or `twentyFourHour`. `displayLocale` is the system locale with this clock applied. |
| `menuBarStyle` | `mostConstrained` | `iconOnly`, `mostConstrained` or `pinnedAccount`, which uses `menuBarAccountID`. |
| `notificationsEnabled` | `true` | Turns notifications on or off. |
| `warningThresholds` | `[80, 95]` | `normalizedThresholds` keeps the values from 1 to 100, without duplicates, in ascending order. |
| `notifyOnReset` | `true` | Whether a reset of a window that was at least half used is announced. |
| `notifyOnPace` | `true` | Whether a pace warning is planned (section 6). |
| `showDockBadge` | `false` | Shows the percentage of the most constrained window on the Dock icon. |
| `hideAccountLabels` | `true` | Hides the account label, which is usually an e-mail address. |
| `showDockIcon` | `true` | Shows Cupo in the Dock. |
| `launchAtLogin` | `false` | Mirrors the login item that Settings last read from the system. The system is the source of truth. |
| `hasCompletedOnboarding` | `false` | Set when the welcome sheet is finished. |
| `offeredProviders` | `[]` | The raw values of the kinds whose detection has been offered to the user. `providersNotYetOffered` gives the others, in catalog order and never `manual`; `markAllProvidersOffered()` records every kind. |
| `offeredTemplates` | `[]` | The identifiers of the templates whose detection has been offered. `templatesNotYetOffered` gives the others, in catalog order, and `markAllTemplatesOffered()` records every template. |

`NotificationLedger` records the identifier and delivery time of each notification already sent.

### Storage protocol

`AppStorage` is everything the engine persists: the accounts, the snapshots, the settings, the history of each account, the notification ledger, the token ledger and the notices about data that was left out when loading. Implementations are safe to call from any thread. `FileAppStorage` writes files; `InMemoryAppStorage` keeps everything in memory, for demo mode and tests. `consumeLoadNotices()` returns each notice once and empties the list. `dataFolderURL()` names the folder the storage keeps its files in, or is `nil` for storage that has none. The token ledger is a cache that can always be rebuilt from the logs, so storage that does not keep it loses nothing.

### Key semantics of the contract

- Providers, the engine and the interface agree on one meaning of a window: a share used, a reset time that may be unknown, a reading state, and a note that says why.
- Every percentage in the contract is a fraction in `0...1`, except the hand-maintained windows, which store a percentage in `0...100` and convert it when they are read.
- Dates are stored as seconds since 1970, so a round trip is exact.

## 3. Infrastructure

`Sources/CupoCore/Infrastructure/` contains the live implementations of the environment, the process confinement and the parsers that every provider uses. Nothing in this folder knows about a particular agent.

### Tolerant JSON

`JSONValue` is the parsed form of a JSON document. It has the cases `null`, `bool`, `number`, `string`, `array` and `object`, and it keeps booleans, numbers and strings apart: `true` is never read as `1`, and `1` is never read as `true`.

- `JSONParser` is a strict RFC 8259 parser. It rejects trailing commas and other input that `JSONSerialization` accepts, so a malformed response is recognized as one. Nesting is limited to 128 levels, which bounds the recursion.
- Numbers are stored as `Double`, which represents every integer up to 2^53 exactly.
- Subscripts never fail: a missing member, a member of a non-object or an index out of range gives `.null`.
- `doubleValue` accepts a number, or a string written in decimal notation. Hexadecimal, `inf`, `nan` and surrounding white space are rejected. `intValue` accepts only a whole number that fits in `Int`.

Providers parse with `JSONValue`, never with a `Codable` struct. A rigid struct fails on the first unknown or missing field, and the providers change their responses without notice. A missing optional field degrades the reading; it does not fail it.

### Dates

`FlexibleDateParser` reads the timestamps that providers send.

- `parse(_:)` reads ISO 8601 text with or without fractional seconds (one to nine digits), with `Z` or a numeric offset (`±HH`, `±HHMM` or `±HH:MM`). Text without an offset is rejected. The parser is written by hand, because `ISO8601DateFormatter` rejects several digit counts that providers send.
- `date(from:)` reads a string as ISO 8601. It reads a number as Unix seconds when the number is below 100 000 000 000, and as Unix milliseconds otherwise.

### Base32

`Base32.decode(_:)` decodes RFC 4648 base32. It is case-insensitive, accepts missing padding, and returns `nil` for an invalid symbol, padding that does not match the length, or a length that cannot end on a whole byte. Grok Bot’s cache file names are encoded this way.

### HTTP

`LiveHTTPClient` implements `HTTPClient` on `URLSession`.

- It copies the configuration it is given, so the caller’s object is never changed. The copy keeps no cookies, no cache and no stored responses, and it ignores any cached data for each request.
- It refuses every redirect. A 3xx response is returned to the caller unchanged, so a bearer token is never sent to a second host.
- It applies `request.timeout` (20 seconds by default) as the inactivity limit, and it limits each request to 60 seconds in total. A response that is still arriving after that is abandoned with the network sentence "The request timed out.". A body larger than 8 MB is refused with an invalid-response error, so one response cannot exhaust memory.
- It maps a transport failure to one of three sentences: "You appear to be offline.", "The request timed out." and "The connection failed.". The URL is never part of an error.
- It returns header names in lower case.
- A caller that cancelled the task receives `CancellationError`, not a network failure, so a cancelled refresh is not recorded as an error.

### Files

`LiveFileAccess` wraps `FileManager`. It follows symbolic links for existence checks, so a dangling link does not exist, and it resolves every link in a path with `resolvingSymlinks(in:)`. Its `fileSize` and bounded `read(from:offset:maxLength:)` serve the token ledger, which reads a log in chunks.

### Processes

`LiveProcessRunner` runs command-line tools, each one confined (section "Helper confinement" below).

- `locate(_:)` returns an absolute path when the file is executable. A bare name is searched in the directories of `ToolSearchPath`, in this order: `/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, `~/bin`, `~/.grok/bin`, `~/.npm-global/bin`, `~/.bun/bin`, `~/.volta/bin`, `~/.cargo/bin`, `~/Library/pnpm`, the bin folder of the newest `~/.nvm/versions/node` version, `/opt/local/bin`, `/usr/bin`, `/bin`, `/usr/sbin` and `/sbin`. A GUI app does not inherit the shell’s `PATH`, so these folders are listed explicitly.
- Children receive only an allow-list of the app’s environment: `HOME`, `USER`, `LOGNAME`, `SHELL`, `TMPDIR`, `LANG`, `LC_ALL` and `PATH`, and only those that are set. Every other variable is dropped, so an exported token or a loader hook cannot reach a helper. `PATH` is the search directories followed by the app’s own `PATH`, because many CLIs are `#!/usr/bin/env node` scripts. `NO_COLOR=1` and `TERM=dumb` keep the output plain. `PWD` is `/` and `OLDPWD` is removed. `CODEX_HOME` is not on the list, so a child started for the default Codex profile cannot read another profile.
- Each child starts in the working directory `/`, in a process group of its own.
- `run(executable:arguments:stdin:timeout:)` drains stdout and stderr at once, so a child that writes a lot never blocks on a full pipe. Each stream keeps at most 8 MB; the rest is read and discarded. It returns the exit status whatever it is. A tool that cannot start throws `notInstalled`. A tool that does not finish within the timeout is terminated and the call throws `network("<tool name> did not finish in time.")`, where the name is that of the original tool.
- `converse(executable:arguments:stdinLines:timeout:isComplete:)` writes the lines to stdin and keeps stdin open. It returns the stdout lines up to and including the first line for which `isComplete` is `true`. It also stops at the timeout, at end of output or at 8 MB of output. The child is closed and terminated before the call returns, whatever the outcome.
- Termination signals the child’s process group. Each child starts in a group of its own, so a helper process that the tool started receives the signal too. The group gets `SIGTERM`, and a group that still has a running member after two seconds gets `SIGKILL`. Output keeps being read for one second after the child exits, so that a grandchild holding the pipe cannot block the call.
- Each child is started with `posix_spawn`, and its pipes are created with close-on-exec set. The parent closes its copies of the child’s pipe ends as soon as the child has started, so end-of-file reaches the readers.
- Cancelling the task terminates the child in the background and makes the call throw `CancellationError`.

Helper classes support these calls: `PipeReader` drains one pipe with a dispatch source and keeps the bytes up to its limit; `StdinWriter` writes on a serial queue, so a write that waits for a full pipe never blocks the caller, and it turns a write to an exited child into an error instead of a `SIGPIPE`; `LineSplitter` splits output into lines and finishes on the completing line; `CompletionGate` is a value that is set once and can be awaited by many tasks; `LogLineScanner` splits a growing log into complete lines, and skips a line longer than its limit.

### Helper confinement

Every child process runs under `sandbox-exec`, with a profile that refuses to read, list or change the user’s personal folders. `HelperConfinement` (`HelperConfinement.swift`, `HelperConfinement+Profile.swift`, `HelperPaths.swift`) holds the rules, and `LiveProcessRunner` applies them to `run` and `converse`. The reasons, the profile text and the exemptions are in `PROVIDERS.md`, section "How Cupo runs other tools".

- `HelperConfinement.standard(home:)` lists the protected folders under the home folder, in both their literal and their physical spelling where a link makes them differ.
- `profile(forExecutable:arguments:home:)` leaves out each protected folder that a needed path lies in. The needed paths are the executable, the absolute and `NAME=/absolute/path` arguments, and the destination of each symbolic link that is a direct child of home. A link whose own path is a protected folder, or lies inside one, exempts nothing.
- `command(executable:arguments:home:)` returns the launcher command `/usr/bin/sandbox-exec -p <profile> <executable> <arguments…>`. It returns the command unchanged when the executable is not an executable file, when the launcher is missing (which is logged once), or when no folder is left to protect.
- `HelperPaths` does the path arithmetic. Containment compares whole path components, ignoring case. Physical spellings come from `realpath(3)`, not from `URL.resolvingSymlinksInPath()`, which would strip `/private` from `/var`.
- `ChildProcess` receives the confinement as a parameter, keeps the original tool’s name for every message, and starts the command it is given.

The confinement applies to every helper: `agy`, `claude`, `codex`, `gh`, `grok`, the keychain tool and the SQLite tool. A test that starts a real process confines it too, unless the test passes `nil`.

### Keychain

`LiveKeychainAccess` reads generic-password items through `/usr/bin/security`, not through `SecItemCopyMatching`. The `security` tool is already on the item’s access list, so a rebuilt copy of Cupo does not prompt for access each time.

- A lookup runs `security find-generic-password -s <service> [-a <account>] -w` with a 10-second limit. The printed secret loses its trailing newline.
- Exit status 44 (`errSecItemNotFound`) means that the item does not exist, and the result is `nil`.
- Any other failure, including a timeout caused by a keychain prompt that nobody answers, throws `needsAuthentication("The keychain item could not be read. Unlock your keychain and try again.")`.
- Detection reads only whether the item exists. It runs the same tool without `-w`, so the secret is never printed or collected.

### Test doubles and the live environment

`ProviderEnvironment.live()` builds the environment of the app: the live HTTP client, file access, keychain and process runner (confined for the same home folder), the home directory of the current user and the system clock. The fakes in `CupoTestSupport` replace each of them; see section 11.

## 4. User-facing strings and localization

Cupo ships in English only. The code still routes every sentence through the localization APIs, so a translation can be added later as one more `.lproj` folder, without changes to the source.

- In SwiftUI, write literals: `Text("Add Agent")`, `Button("Refresh")`, `Label("Settings", systemImage: "gear")`.
- A `String` that comes from Core or from a provider, such as a window title, a note, a status message, a forecast sentence or a fact, is shown with `Text(LocalizedStringKey(string))`, so that a translation is used when one exists. Text that the user typed, such as the name of an agent or a window, its notes and a custom window title, is shown with `Text(verbatim:)`, because it is not a catalog key and must appear exactly as typed.
- Outside SwiftUI, in Core presentation logic, provider messages and notifications, build each sentence with `String(localized: "Resets in \(countdown)")`. Never concatenate fragments of a sentence; one sentence is one `String(localized:)`.
- Infrastructure sentences, such as the transport messages and the process messages, are built the same way.
- Do not use `Bundle.module`. Lookups go to `Bundle.main`, which is the app bundle at run time. In tests no table exists, so the English text comes back, and tests assert against that text.
- Functions that format dates take `calendar:` and `locale:` parameters with the current calendar and locale as defaults, so that tests can pin them.
- Weekday and month names in reset times are English, whatever the system language, because the interface is English only. Only the clock time follows the locale’s hour cycle.

## 5. Persistence

`Sources/CupoCore/Persistence/` implements `AppStorage` as a set of documents in one folder. Its rules are the same for every document.

### Location and layout

- `FileAppStorage(directory:)` keeps every document in one folder. `FileAppStorage.defaultDirectory()` returns `$CUPO_DATA_DIR` when it is set and not blank, and `~/Library/Application Support/Cupo` otherwise. A value beginning with `~` is expanded.
- `accounts.json` holds the agents. `snapshots.json` holds the latest snapshot of each agent. `settings.json` holds the settings. `notifications.json` holds the notification ledger. `token-ledger.json` holds the token ledger. `history/<account uuid>.jsonl` holds the usage samples of one agent.
- A history file of the earlier format, `history/<account uuid>.json` (one JSON array), is read once, merged into the line file and removed by the first compaction of the run.
- Every operation runs under one lock, so calls from any thread are serialized. The lock is not reentrant: a method that holds it does not call another locked method.
- A copy takes an exclusive lock on `cupo.lock` in the folder when it claims the folder at launch. The lock is released by the operating system when the copy exits. A second copy that finds the lock held reads and writes nothing, starts no scheduler, and shows the storage message "Another copy of Cupo is already using this data folder. Quit that copy, then open Cupo again." It stays in that state until it is restarted.
- A data folder that is one of the tool homes `~/.claude`, `~/.codex`, `~/.grok` or `~/.gemini` is read only. Cupo never writes, moves or copies a file in it.

### Format

- The documents are pretty-printed with sorted keys. A line of the history file is one JSON object, with sorted keys, followed by a line break.
- Dates are written as seconds since 1970, so a round trip is exact.
- A non-finite number (`inf`, `-inf` or `nan`) is written as a string, so one odd value does not make a whole document unsaveable.

### Files, modes and atomic writes

- The folder is created with mode `0700` when a copy claims it at launch. A write recreates it if it has been removed while Cupo runs, and then writes the accounts, the settings and the notification ledger back from memory, so a removed folder does not lose them. A read never creates a file or a folder.
- Each document is written to a temporary file and moved into place, so a reader sees either the old file or the new one. The file then gets mode `0600`.
- A missing file is not an error. `loadAccounts()` returns `nil`, which means a first launch, and the other loads return empty or default values.

### The usage history

- A sample is appended to the account’s line file. An ordinary append never rewrites the file, and it restores the file’s owner-only mode before writing. Samples that a failed append could not save stay in memory and are written with the next append, so one failed write does not lose them.
- The file is compacted when it is loaded, when a legacy file is migrated by the first append of a run, and whenever more than 500 lines have been appended since its last compaction. Compaction drops samples older than 45 days, measured from the clock, keeps at most 6000 samples per account, dropping the oldest first, and sorts by time. A compaction that cannot be written leaves the files as they were.
- `deleteHistory` removes one account’s line file and any legacy file. An undecodable file is quarantined before it is removed. `clearHistory` in the model deletes the history of every account.

### The token ledger document

`token-ledger.json` is the document of `TokenLedger` (section 7). It is a cache, so a document that cannot be decoded, or that has another version, is discarded and the logs are counted again. A document that cannot be read is never written over; its in-memory copy is still pruned to the retention period, so a run that cannot save does not grow without bound. A backlog belongs to the account whose logs were too large, so another account finishing does not close it or force a save. A log that is smaller or older than the ledger remembers is read from the start; so is a log of exactly the same length with a newer modification date, which is how a truncate-and-regrow rotation can look.

### Unreadable documents

- A document that exists but cannot be decoded at all is moved aside as `<name>.corrupt-<unix seconds>`, and the document is then treated as missing. If that name is taken, `-2`, `-3` and so on are added, up to 1000 names. It is never deleted and never overwritten.
- A document that is a list or a map, namely the accounts, the history files and the snapshots, is decoded one entry at a time. An entry that cannot be decoded is left out, and the others are still read. An entry of `snapshots.json` also needs a key that is an account identifier. A history line that cannot be decoded is left out in the same way, which includes a torn last line of an interrupted write.
- Before such a document is saved again, the original bytes are kept under the same kind of quarantine name, with owner-only permissions. A copy that holds exactly the same bytes is not made twice; if its mode was changed, the mode is repaired before it is reused.
- A document that cannot be read because the file cannot be accessed stops the save with the bytes untouched. A document that cannot be saved leaves the previous file in place.
- The engine remembers which of the accounts, settings and ledger files it could not read in this run, and it does not save over them until the next launch. The same protection applies to each account’s history file.

### Load notices

When a list document or a history file leaves out one or more entries while it is loaded, Cupo records one sentence for that document, for example "2 saved agents could not be read and were left out. A copy of the original file was kept in Cupo’s data folder." `consumeLoadNotices()` returns each sentence once. The engine reads them after loading and shows them as the storage message until the app restarts. A history file is compacted lazily, so its notice can arrive the first time that account’s history is read; the model consumes notices after every history load as well, not only during launch.

### Settings and snapshots

- `saveSettings` replaces the settings file. The file is read first, under the same rules, so that an unreadable file is quarantined and not overwritten. A settings file that holds none of Cupo’s keys belongs to another tool and is left alone.
- `saveSnapshots` replaces the snapshot file with exactly the snapshots it is given. The engine removes the snapshots of deleted agents before it saves, so a deleted agent does not reappear.
- A save never replaces a file that holds none of Cupo’s keys. Such a file is left untouched, and the failure is reported in the interface.

### Backups and exports

- `BackupDocument` writes and reads a `CupoBackup`: a JSON document marked `net.fnxlabs.cupo.backup`, version 1, with the export time in ISO 8601, the agents and the settings. It holds no sign-in token and no history.
- Reading refuses a file larger than 25 MB, a foreign file, a format version newer than the build and two agents with one identifier, before any of the current state changes.
- `AppModel.makeBackup(at:)` encodes the current agents and settings. `AppModel.restoreBackup(_:)` cancels the reads and catch-up work of the current agents, replaces the agents and settings, clears the snapshots, saves both documents and starts a read of each enabled agent. A pinned menu bar agent that is not in the backup becomes no pin.
- `AppModel.usageHistoryCSV()` names each window from the latest snapshot where it can and returns the CSV of `UsageHistoryExport`. History that is not cached is read off the main actor, so a large file does not freeze the window. If any agent’s history cannot be read, it throws `UsageHistoryExportError` instead of returning a file that silently leaves that agent out. The Settings tab writes it to the file that the user chooses.
- The save and open panels are AppKit’s `NSSavePanel` and `NSOpenPanel`, used from the Privacy & Data tab. Export and import are disabled in demo mode and while another copy holds the data folder.

### Errors

Every failure is a `PersistenceError` whose message names the file and never shows its contents. The engine turns it into one sentence for the interface.

## 6. The refresh engine

`Sources/CupoCore/Engine/` holds the model that the interface observes, the schedule that refreshes the agents, the token ledger and the pure rules that decide what is stored and shown.

### Pure rules

**Snapshot reduction.** `SnapshotReducer.reduce` folds one attempt into the snapshot of an account.

- A success replaces the windows, facts, source and data date with the reading’s values. `status` becomes `ok`, and `fetchedAt` and `lastSuccessAt` become the attempt’s time. The plan and the account label come from the reading, and the previous values are kept when the reading has none.
- A failure keeps every value of the previous snapshot and changes only `fetchedAt` and `status`. With no previous snapshot, the result has no windows, and its source is `liveAPI`.

**Scheduling.** `RefreshPolicy` decides when an account is next refreshed. Its constants are:

| Constant | Value | Meaning |
| --- | --- | --- |
| `minimumSpacing` | 60 s | Two automatic attempts of one account are never closer than this. |
| `userInitiatedSpacing` | 5 s | A Refresh that follows an attempt within this time is ignored. |
| `resetGrace` | 20 s | A refresh is due this long after a window’s reset, so the provider has started the new window. |
| `blockedRetryInterval` | 600 s | The retry cadence after a failure that needs the user to act. |
| back-off | 60 s, 120 s, 300 s, then 900 s | The delay after the first, second, third and later consecutive transient failures. |

The rules that use them:

- With no previous attempt, an account is due now.
- After a success, the next attempt is one refresh interval after the last attempt.
- After a transient failure (`network`), the next attempt is the back-off delay after the last attempt.
- After `rateLimited(retryAfter:)`, the delay is the longer of the provider’s `Retry-After` (120 seconds when none is sent) and the back-off.
- After any other failure, the delay is the longer of the refresh interval and `blockedRetryInterval`.
- If an enabled window with a current reading has a reset time in the future, the attempt is pulled forward to that reset plus `resetGrace`, when that is earlier.
- The result is never earlier than the last attempt plus `minimumSpacing`.

**History.** `HistoryRecorder.pointsToRecord` decides which samples a successful reading adds. A window gets a sample when it counts (not disabled, with a current reading), and when it has no earlier sample, when its usage has changed by at least 0.001 (compared with a tolerance of 1e-9), when its reset time has changed, or when 30 minutes have passed since its last sample.

**Notifications.** `NotificationPlanner.events` plans the notifications of one refresh. Nothing is planned unless notifications are enabled, the reading succeeded and a previous snapshot with windows exists, so the first reading never produces a burst. Disabled windows are ignored, and a window is matched with its previous state by `id`. A window that has no current reading produces no threshold or pace notification, and a reset notification needs a current reading before the reset.

- *Threshold.* The highest threshold `t` in `normalizedThresholds` that the window has reached (`usedFraction >= t / 100`, compared with the same tolerance of 1e-9) is announced when the window was below `t` before, or when it belongs to a different period now. The identifier is `threshold|<account>|<window>|<t>|<period>`.
- *Reset.* A window that was at least half used, that is now in a different period and that shows less usage is announced, when `notifyOnReset` is on. The window may be outdated now: a reset is still announced. The identifier is `reset|<account>|<window>|<previous period>`.
- *Pace.* A pace warning is planned at most once per window period, when `notifyOnPace` is on, the window is at least a quarter used and below the highest warning threshold, and the forecast (section 8) says that the window runs out at a time that lies at least ten minutes from now and at least fifteen minutes before its reset. The identifier is `pace|<account>|<window>|<period>`.
- Two reset times belong to the same period when both are unknown, or when both are known and differ by at most 120 seconds. The period part of an identifier is the reset time in whole minutes since 1970, or `none`.
- An event whose identifier is already in the ledger is dropped. `recording` marks the delivered events with their time and removes ledger entries older than 45 days.

**Account operations.** `AccountFactory` names, creates, copies and orders accounts.

- `uniqueName` returns the base name when no account has it, and otherwise `base 2`, `base 3` and so on.
- `makeAccount` names the account after the provider’s display name and places it last. A hand-maintained account (the custom agent and the Gemini app) starts with two windows, "5-hour window" and "Weekly", whose usage is not entered yet (`usedUpdatedAt` is `ManualWindow.neverEntered`), and whose first reset is one period from now.
- `duplicate` gives the copy a new identifier, the name "<name> copy" (made unique), new identifiers for its manual windows, and the position after the original.
- `normalized` sorts accounts by `sortIndex`, then by creation time, then by their order in the input, and renumbers `sortIndex` from zero.
- `sortAccountsByName()` orders the accounts by `localizedStandardCompare` of their names, keeping the relative order of equal names, and renumbers them. It is offered by "Sort Agents by Name" in the View menu.

### The model

`AppModel` is the observable state of the app. It is `@MainActor` and `@Observable`.

- **Observed state.** `accounts` (always normalized), `snapshots`, `refreshingAccountIDs`, `hasLoaded`, `pendingDiscovery` and `pendingDiscoveryScope` (the question that discovery asks), `lastStorageError`, `isDataFolderInUse` and `settings`. Each is written only by the model’s own methods. Assigning a changed value to `settings` saves it.
- **Preferences.** `resetPreferences()` returns every preference to its default and saves it. Onboarding and the offered lists are kept, so the welcome and New Agents sheets do not return; the login item is left as the system has it.
- **Collaborators.** The storage, the environment, the registry, the token logs, the token ledger and the tick interval, which is 15 seconds by default. `notificationHandler` receives the events of each refresh on the main actor. It is not set for demo mode.
- **Bookkeeping.** For each account: the last attempt, the consecutive failures, the last error, the configuration revision, the token of the attempt that owns the in-flight mark, the history in memory, and the refreshes that the scheduler and the edits started. The files that could not be read in this run are also recorded.

### Lifecycle

- `start()` is idempotent. The first call loads the saved state and then starts the scheduler. A later call waits for the same load and does not start a second scheduler. After `stop()`, a later call starts the scheduler again.
- Loading reads the settings, the accounts, the snapshots and the ledger. Snapshots of accounts that no longer exist are dropped. A storage failure is reported, and the app continues with defaults or empty data.
- **Discovery on first launch.** When no accounts file exists, nothing is added. After loading, `discoverAfterLoading(isFirstLaunch:)` runs `discoverAgents(.firstLaunch)` and fills `pendingDiscovery` with the result, which the welcome sheet shows. The result may be empty; the sheet then says so.
- **Discovery later.** A launch of a user who finished onboarding fills `pendingDiscovery` with `discoverAgents(.newSinceLastOffer)`: the provider kinds and templates that were never offered, that are detected on this Mac and that have no account. When that list is empty, everything is recorded as offered and nothing is asked. An install that predates the offer records is seeded, so that every kind except `geminiApp`, `openCode` and `gitHubCopilot` counts as offered, and the templates it can see are offered once.
- **Answers.** `addDiscoveredAgents(_:)` adds one account per agent, providers first and then templates, in catalog order, starts their first refreshes, records everything as offered, and completes onboarding for a first-launch answer. `dismissPendingDiscovery()` records everything as offered and adds nothing. `discoverAgents(.everything)` serves "Scan for Agents…" and never changes `pendingDiscovery`. In demo mode discovery asks the providers, which answer with synthetic data, but it never looks at the templates; `setDemoDiscovery(_:scope:)` fills the question in demo mode only.
- The scheduler runs `startDueRefreshes()` at once, then sleeps for the tick interval (15 seconds by default), with a tolerance of a third of it, so that macOS can coalesce its timer with others. It repeats until it is stopped. While no account is enabled, no scheduling task is alive and no timer is armed; the scheduler starts again when an account is added or enabled.
- `handleWake()` runs one `tick()`. The app calls it when the Mac wakes.
- `prepareForTermination()` is awaited by the quit path for at most two seconds. It marks the model as terminating, so that no refresh or catch-up count starts or goes on, cancels the background and edit refreshes it knows about, waits for them, stops the scheduler and the catch-up counts, flushes the token ledger and saves the state that was not saved yet. A provider answer that arrives after the final save is discarded instead of writing a snapshot or history sample.

### Scheduling passes

`tick()` refreshes every enabled account whose next attempt is due at the current time, at most three at a time, and returns when all of those refreshes have finished. `startDueRefreshes()` starts a background refresh for **every** due account and returns at once; the scheduler uses it on every pass, so after launch or wake no due account waits a whole pass to start. An account that is already refreshing is skipped. Every refresh’s provider read takes one of three shared read slots, whichever refresh started it, so a scheduling pass, a wake pass, the Refresh commands and the edits together never run more than three refresh reads at once. The editor’s Test Connection is the one read outside the slots: it changes no state and runs only when the person asks. The Refresh All command refreshes each enabled account through `refresh(id:)`. `refreshAll(userInitiated:)` includes a disabled account only when `userInitiated` is `true`.

- `refresh(id:userInitiated:)` does nothing when the account is missing, when it is disabled (for an automatic refresh), when it is already refreshing, or, for a user-initiated refresh, when its last attempt was less than `userInitiatedSpacing` ago. An attempt that lies after the current time, which happens when the Mac’s clock has been set back, does not count as recent, and it counts as due for the schedule, so a backward clock change never suppresses a refresh.
- It marks the account as refreshing, awaits the provider and folds the outcome into the snapshot. The mark is cleared even when the provider throws.
- A refresh that finds the three read slots taken waits in a first-in, first-out line. A waiting read is suspended, never polled, and a finished read hands its slot to the read that has waited longest. An account deleted while it waited is not read at all. The provider call then has `fetchDeadline` to answer, counted from the moment the slot is taken, so the wait for a slot is not part of the deadline.
- A cancelled attempt records no outcome, and the previous attempt time is restored, so the cancellation does not delay the next refresh.
- A provider error becomes the failure of the attempt. Any other error becomes `invalidResponse("Unexpected error.")`.
- Each provider call runs under a deadline of 120 seconds (`fetchDeadline`). A call that has not answered by then is abandoned and recorded as a network failure with the sentence "The provider did not answer in time.", so one stalled request cannot hold its account or the schedule for the other accounts.
- A successful reading first gets its token figures (section 7), within a deadline of 20 seconds (`tokenCountingDeadline`). A count that is not ready in time leaves the reading without figures, and the count goes on for the next refresh.
- An outcome is discarded when the account was deleted while the provider worked, or when its configuration was edited meanwhile. In the second case the next pass retries.
- After a success: the failure count is reset, the history is recorded and the notifications are planned. After a failure: the failure count rises and the error is stored.

### Edits that start a refresh

`addAccount`, `duplicateAccount` and `updateAccount` start a refresh at once for an enabled account when the account is new or copied, or when its provider, its settings, its manual windows or its enabled flag has changed. `setEnabled` starts one when an account is enabled. Such a refresh is not restarted while one is running. `deleteAccounts` cancels the refresh of a deleted account and clears its bookkeeping.

### Reading the model

- `displayWindows(for:at:)` returns the snapshot’s windows as they should be shown at a time: each window is projected at that time, so a window whose reset has passed is empty.
- `history(for:windowID:)` returns the samples of one window, oldest first.
- `nextRefreshDate(for:)` returns when an enabled account is next due.
- `testConnection(for:)` reads an account once and returns the result. It changes no stored state.
- `detectAll()` asks every provider whether its agent is set up.

### Storage failures

Failures never crash the app. Each failure of a file is recorded against that file, as a `StorageTarget`: accounts, settings, ledger, snapshots or one account’s history. `lastStorageError` is the message the Overview shows. It is the load notices (section 5), in the order they were reported, followed by the newest failure that no later successful write of the same target has resolved, all joined with a space. A success on one target does not clear another target’s failure.

### Demo mode

Demo mode builds an `AppModel` with `isDemo` set, the demo registry, in-memory storage seeded with the demo accounts, history and snapshots, and a `DemoEnvironment` that refuses every request: its HTTP client fails, its files and keychain are empty, and its process runner starts nothing. Even a provider registered by mistake cannot reach the network, the keychain, the user’s files or a tool. No token is counted, no notification is delivered and no agent is added from demo mode.

## 7. Token counting

Some agents keep session logs on this Mac that record the tokens of each request. Cupo counts them per usage window so that the interface can say, beside a percentage, roughly how many tokens that is. Two agents have readers: Claude Code and Codex (`LiveProviders.tokenLogs()`). The formats of their logs and the rule that repeats are counted once are in `PROVIDERS.md`, section "Token counts".

- **The readers** (`ClaudeCodeTokenLog`, `CodexTokenLog`) list the log files that were modified since a given time, and turn one line into a `TokenSample`. A byte search rejects most lines before any parsing. Only the token numbers, the timestamp and the identifier of a line leave the reader.
- **The ledger** (`TokenLedger`, an actor) counts the samples of an account’s logs for a set of intervals. It keeps, for each log file, its byte offset, its size, its modification time, the identifiers of its most recent samples and the tokens of each minute. All of the reading happens on this actor, never on the main actor. A call reads only the bytes that arrived since the previous call, so a log is read once however often it is counted.
- **Repeats.** A request that a log mentions on several lines is counted once, at its largest tally. A later line that raises one of its counts adds only the excess, to the minute of the request’s first line, so the totals do not depend on where a read stopped. The identifiers of the most recent 512 samples of each file are kept between calls (`RecentRequests`). A sample without an identifier is always counted.
- **Bounded work per call.** One call reads at most 256 MiB of new bytes, in chunks of 1 MiB, and reports `.backlog` while unread data remains (`TokenCountResult`, from `count(for:reader:intervals:)`). The next call continues where the previous one stopped. A line longer than 8 MiB is skipped. A file that is smaller, or older, than when it was last read is read again.
- **Retention.** Files not listed for 35 days, and minutes older than that, are dropped when the ledger is saved. The ledger is written as `token-ledger.json` in the data folder, and only when it has changed: at most once every ten minutes while it keeps changing (`TokenLedger.saveInterval`), at once when a backlog completes, and on termination (`prepareForTermination()` flushes it). A ledger that was not saved only means that its logs are read again at the next launch.
- **Document version.** The saved document carries a version. A document of another version, or one that cannot be decoded, is discarded and the logs are counted again. A document that cannot be read is not overwritten in that run.
- **Figures on windows** (`AppModel+Tokens`). `withTokenFigures` counts the windows that count (`WindowRanking.reportsUsage`) and have a start that is not after now, over `[start, now]`. `TokenFigures.apply` sets `tokensUsed` to the fresh count, `tokenBreakdown` to the four counts and `estimatedTokensLeft` to the estimate (`TokenEstimate`). A count that is not ready within `tokenCountingDeadline` (20 seconds) leaves the reading without figures. A backlog starts one catch-up count for the account, which writes the figures into the snapshot when it finishes (`AppModel+TokenCatchUp`: utility priority, at most 200 calls, no provider read). Counting never fails and never delays a refresh beyond the deadline. Demo mode and agents without a reader are never counted.
- **The estimate** (`TokenEstimate`) extrapolates the tokens left from the tokens used and the share used, and is given only between 5% and 99.5% used. A budget’s remainder is exact and is not an estimate.
- **Presentation.** `TokenSummary.line(for:)` writes the one-line summary, with "≈" for an estimate and without it for an exact remainder. `TokenFormatter` writes counts with three significant digits and the units k, M, B and T. Both are in `CupoCore/Presentation`.
- **The probe** (`cupo-probe --tokens`) builds its own ledger over an in-memory storage, so a count never writes to the data folder, and calls it repeatedly until the count is complete or 60 calls have been made (`ProbeTokenRunner`).

## 8. Presentation helpers

`Sources/CupoCore/Presentation/` holds the pure rules that the interface uses. Every helper is a function of its inputs, so it is tested without the interface.

- **`Severity`** orders the usage of a window: under 60% is `normal`, under 80% is `elevated`, under 90% is `warning`, under 99.5% is `critical`, and everything above is `exhausted`. Values outside `0...1` are clamped first. A window that does not count has no severity.
- **`PercentFormatter`** formats a fraction as a whole percentage. It shows "0%" and "100%" only at the exact ends, and "<1%" and ">99%" where rounding would otherwise show them. `headline(for:mode:)` returns the value and caption of a window in the display mode: "78%" with "left", or "22%" with "used". A window that does not count (disabled, or without a current reading) returns an em dash with no caption.
- **`CountdownFormatter`** rounds the remaining time up to whole seconds. In the compact style, zero reads "now", under a minute reads "42s", under an hour reads "12m 05s", under a day reads "4h 05m" and longer reads "6d 16h". The spoken style reads the same spans in words, with the singular forms correct. `refreshInterval` gives the time until the displayed text next changes. Below one hour the text changes every second, so the interval is one second.
- **`ResetDescriber`** writes a reset time. `absolute` gives "Today 17:49" for the same day, "Tomorrow 09:00" for the next day, a weekday name within the next six days, and otherwise the day and an abbreviated month, such as "18 Oct 04:59". The day and month names are English. The clock time follows the hour cycle of the locale it is given. `line` gives the status of a window: "Not applicable right now" when it is disabled, "Resets in 4h 05m" when the reset is ahead, "Resets now" when it has passed, "Starts with your next request" when it has not started and has no usage, and "Reset time unknown" otherwise.
- **`AgeFormatter`** writes the age of a moment: "just now" under a minute, and "2m ago", "3h ago" and "2d ago" after that. A future date also reads "just now".
- **`Forecast`** projects a window’s usage to its reset from its recent history. Its outlooks are `notEnoughData`, `idle`, `onTrack`, `tight`, `willRunOut` and `exhausted`.
  - A window that does not count (disabled, or without a current reading), has no reset time, or whose reset has passed has the outlook `notEnoughData`. A window that has not started has the same outlook, with the flag `notStarted`. A window that is at least 99.5% used is `exhausted`.
  - The rate comes from the samples of the current period that fall in a look-back of one fifth of the window, kept between 30 minutes and 24 hours (2 hours when the length is unknown). It is the usage gained between the oldest of those samples and the reading, divided by the hours between them. The samples must span at least 10 minutes. Otherwise, when the window’s start is known and at least 5% of the window has elapsed, the average since the start is used.
  - A reading is placed at its own time, `readingDate`, when that is earlier than now, so a cached reading is not diluted by the time since it was taken.
  - A rate of zero or less is `idle`. A projection of 100% or more is `willRunOut`, with the instant it is reached. A projection from 85% is `tight`, and anything else is `onTrack`.
  - `summary(now:)` gives the sentence for each case: "Nothing used yet" for a window that has not started, "Not enough history to forecast yet", "No recent usage", "On pace to reach 64% by the reset", "At this pace it runs out in 1h 30m, before the reset" (or "At this pace it runs out before the reset" without a known instant, and "At this pace it may already have run out" when the instant has passed), and "Limit reached".
- **`WindowRanking`** chooses and arranges windows. `reportsUsage` is the rule that a window counts. `mostConstrained` returns the most used window among the windows that count; on a tie, the window that resets sooner wins, a known reset beats an unknown one, and otherwise the first given wins. `nextReset` returns the soonest future reset among the windows that have usage. `grouped` returns the groups in order of first appearance, each with its windows ordered by kind. A blank group name counts as no group.
- **`MenuBarSummary`** describes the menu bar item: the used fraction the gauge draws, the text, the severity, the account and the window. It considers enabled accounts only. In the pinned style, a missing or disabled pinned account falls back to the most constrained window of all enabled accounts.
- **`OverviewSummary`** counts the enabled accounts and the accounts that need attention: those whose status is not `ok`, or whose most constrained window is at warning or above. It also gives the next reset, and one `AttentionItem` for each account behind the count. Each item carries the account identifier, so two agents with the same name stay distinct.
- **`UsageHistoryExport`** turns the stored history into rows and a CSV document. It follows the account order, then the sample time and window identifier, writes dates in ISO 8601 and percentages with a dot and two decimals whatever the system locale, and quotes a field that holds a comma, a quote or a line break. A field that begins with `=`, `+`, `-`, `@`, a tab or a carriage return gets an apostrophe in front, so a spreadsheet reads an agent’s name as text and never as a formula.
- **`StandardWindow`** gives the four standard windows their identity, kind, title and length (section 9). **`WindowNotes`** holds the notes that a window carries when a provider has nothing more specific to say: "Starts with your next request", "Not applicable right now", "Not entered yet" and "Not updated since the last reset".
- **`DemoData`** and its catalogue define thirteen synthetic agents: the built-in kinds except GitHub Copilot, the custom agent, the Cursor template, and three extra accounts that cover the paused, the unreachable and the long-name states. Their readings are deterministic for a given time and cover every state the interface shows, including a window that has not been entered. `DemoData.history` gives the samples and `DemoData.snapshots` the starting snapshots.
- **`ResetInstant.rounded(_:)`** rounds a reset instant to the nearest minute, and a half minute rounds up. Every clock time and every countdown of a reset is computed from the rounded instant, so that the two always agree.
- **`DateFormatterCache`** reuses the configured date formatters, keyed by calendar and time zone, locale and pattern, under a lock, so that the interface does not create a formatter on every redraw.
- **`FractionMath`** clamps values to `0...1`, and treats a value that is not finite as zero.

## 9. Providers

Each built-in agent is one provider in `Sources/CupoProviders/<Name>/`. The file `docs/PROVIDERS.md` is the specification of every provider: the files and keychain items it reads, the requests it sends, the responses it expects, how each response becomes windows, and the message for each failure. The code follows that document, and a change to a provider changes the document in the same commit.

Every provider follows the same pattern:

- It is a stateless `struct` that conforms to `UsageProvider` and has a `public init()`.
- Its `detect` checks that a file, a folder or a keychain item exists, without a request and without running a tool.
- Its `fetchUsage` reads the credential, requests the usage, maps the response to windows and returns a `ProviderReading`. Each failure becomes exactly one `ProviderError`.
- Parsing and mapping are pure functions in their own files, so they are tested without the fetch flow.
- Every setting override is read through `account.setting(...)`, and every path through `environment.expandingTilde`.
- The standard windows (5-hour, weekly, daily and monthly) have one identity each, defined once in `StandardWindow` in `CupoCore` and used by every provider.

The providers are:

| Provider | Reads | Renews an expired session by |
| --- | --- | --- |
| `ClaudeCodeProvider` | The `Claude Code-credentials` keychain item, or `~/.claude/.credentials.json`, from `api.anthropic.com`. | Running the Claude executable (`cliPath` setting, or the located `claude`) with `-p /usage` in print mode, which makes the CLI renew and save its own session without starting an agent turn. |
| `CodexProvider` | `~/.codex/auth.json` (or the Codex home), from `chatgpt.com`. | Asking the Codex CLI through `app-server`. A second profile starts the CLI with `CODEX_HOME` set through `/usr/bin/env`. |
| `AntigravityProvider` | Nothing. It runs `agy -p /usage --output-format json`. | Nothing. Cupo does not read the Antigravity token. |
| `GeminiAppProvider` | Nothing. The windows are entered by hand. | Not applicable. |
| `GeminiCLIProvider` | `~/.gemini/oauth_creds.json`, from `cloudcode-pa.googleapis.com`. | Renewing the access token in memory from the refresh token, with the CLI’s public OAuth client. |
| `GrokBuildProvider` | `~/.grok/auth.json` (or the Grok home), from `cli-chat-proxy.grok.com`. | Running `grok models`. |
| `GrokBotProvider` | The weekly-usage cache of the Grok Bot app. No request is made. | Nothing. |
| `OpenCodeProvider` | OpenCode’s SQLite database, read by the system `sqlite3` tool in read-only mode, and the OpenRouter key allowance from `openrouter.ai` when a key is saved. | Not applicable. |
| `GitHubCopilotProvider` | The token of the GitHub CLI (`gh auth token`), then the Copilot allowances from `api.github.com`. | Not renewed by Cupo: the GitHub CLI signs in again. |
| `ManualProvider` | The windows entered in the editor. Nothing is read. | Not applicable. |

Three rules apply to every one of them:

- **Credentials are read, never written.** Cupo never writes to another tool’s files or keychain items.
- **A rotating session is renewed only by its own tool.** Claude Code, Codex and Grok Build sessions are renewed by running their CLI. The Gemini CLI access token is renewed in memory, and no token is written to disk. `CredentialRenewalGate` serializes the renewals that write one credential file, keyed by that file or profile, so a refresh, a connection check and a restore cannot run two CLI renewals of the same rotating sign-in at once.
- **Requests go to the provider’s own hosts only**, as `PROVIDERS.md` lists them. A redirect is refused.

`LiveProviders.registry()` registers the ten providers, GitHub Copilot among them. `LiveProviders.tokenLogs()` registers the two token-log readers. `cupo-probe` runs the same `detect` and `fetchUsage` for a default account of each kind, one after another, and prints the result. It never prints a token and prints an account label only when asked.

To add a provider: implement `UsageProvider` in a new folder, add the kind to `ProviderKind` and its descriptor to `ProviderCatalog`, register the provider in `LiveProviders`, add tests in `Tests/CupoProvidersTests/<Name>/`, and document its requests, mappings and messages in `PROVIDERS.md`. A provider that reads usage from a log adds a `TokenLogReader` as well.

## 10. The user interface

### Scenes

`Sources/Cupo/CupoApp.swift` defines the app. The model is created and started in the initializer, so it keeps refreshing when no window is open. It declares three scenes:

- `Window("Cupo", id: "main")`, the main window. Its default size is 1080 × 720 points, and `--window-size` changes it. Its minimum size is 780 × 520. Session restoration is disabled.
- `MenuBarExtra` with the window style, showing `MenuBarContentView` in a popover that is 340 points wide and at most 560 points high, and `MenuBarLabelView` as the menu bar label.
- `Settings`, showing `SettingsView` in a window that is 520 points wide. The window takes the height of the selected tab; the Privacy & Data tab caps its form at 620 points and scrolls, so the window stays on a laptop display.

The app’s menu commands are defined by `CupoCommands`. `AppDelegate` keeps the app running when its last window closes, refreshes the agents when the Mac wakes, applies the Dock icon and the appearance (the saved choice, or the launch override), starts the Dock badge, and opens the preview windows that the visual checks request (Settings, the menu bar popover, the component gallery and its motion section). `MainWindowOpener` opens the main window once the menu bar item has appeared, because SwiftUI does not always open it at launch with some arguments.

### Navigation

`AppRouter` is the navigation state of the main window: the sidebar selection (`SidebarSelection`: the Overview or one agent), the sidebar search text (`agentSearchText`, which the menu commands read too), the open editor sheet (`EditorMode`: add, or edit one agent), the open Update Usage sheet (`UsageUpdateRequest`, for a hand-maintained agent), the deletion awaiting confirmation, whether the welcome sheet is open, and the settings tab requested on the command line. Every control changes navigation through the router, so a menu command, a card and a toolbar button agree. `apply(_:accounts:hasCompletedOnboarding:)` applies a launch route once the saved state has loaded. `selectAdjacentAgent(in:step:)` moves the selection through the visible agents with `AgentNavigation`, wrapping around the ends.

`RootView` owns the split view with the sidebar and the detail column, the editor sheet, the Update Usage sheet, the welcome sheet, the New Agents Found sheet, the Agents on This Mac sheet and the single confirmation dialog for deletion. The welcome and New Agents Found sheets show the same discovery list, and the New Agents Found sheet is not shown while the welcome sheet is open. While a sheet is open, the menu commands that would change what it shows are unavailable (`CommandAvailability`): the agent commands wait for the sheet to close, and Update Usage is offered only for a hand-maintained agent. Refresh All is not blocked by a sheet; it is disabled only when no agent is enabled.

### Folders

- `App/`: the main window, the router, the toolbar and menu commands, the launch options, the shared agent actions, the agent diagnostics report, the agent navigation rule, the deletion prompt and the background window placement.
- `Dashboard/`: the Overview, the sidebar, its search rule, the agent cards, the forecast footer, the subtitles, the Update Usage footer of a hand-maintained agent and the summary tiles.
- `Detail/`: the agent detail, its header and its cards, the window panels and the history chart.
- `Editor/`: the editor sheet, the provider gallery, the form, the windows of a hand-maintained agent, the data source with Test Connection, the appearance, and the rules that validate and merge a draft.
- `Usage/`: the Update Usage sheet and its rules.
- `MenuBar/`: the menu bar label and popover, and the gauge image.
- `Settings/`: the settings tabs and their rules.
- `Onboarding/`: the welcome sheet, the New Agents Found sheet, the Agents on This Mac sheet, the discovery list that they share and its rules.
- `Soak/`: the `--soak` run, compiled in debug builds only.
- `Services/`: notifications and their wording, the Dock badge, the login item, the Dock icon and the appearance choice.
- `Components/`: the shared views (gauges, rings, bars, rows, banners, badges, countdowns and token lines) and `ComponentGallery`, which shows every component in every state for visual checks.
- `Theme/`: the tokens, the severity colours, hexadecimal colours and the card style.
- `Motion/`: the motion tokens and their policy, the button styles, the symbol roles and the activating button (section "Motion" in `DESIGN.md`).
- `SelfTest/`: the interface self-test, compiled into debug builds only.

### Model wiring and actions

`AppModelFactory` builds the model for the launch options. In live mode it uses `LiveProviders.registry()`, `LiveProviders.tokenLogs()`, `FileAppStorage` in the data folder and `ProviderEnvironment.live()`. In demo mode it uses the demo registry, the in-memory storage and the refusing environment. `NotificationWiring.connect` sends each refresh’s events to `NotificationService` in live mode only.

`AgentActions` is the one place that carries out the actions on agents: refreshing one or all of them, duplicating, pausing or resuming, opening the usage page and deleting. The toolbar, the menu, the sidebar, the cards and the popover all call it, so one action behaves the same wherever it is started.

### Services

- `NotificationService` delivers the events of a refresh through `UNUserNotificationCenter`. The request identifier is the event’s identifier, so a repeated event replaces its earlier notification, and the thread identifier is the account’s identifier. The service does nothing unless `Bundle.main` is an application bundle, because the notification centre cannot be used outside one. `NotificationText` builds the wording of the threshold, reset and pace notifications as a pure function. `NotificationAuthorization` maps the system status to `unavailable`, `notDetermined`, `denied` or `allowed`.
- `DockBadgeController` sets the badge of the Dock icon to the percentage of the most constrained window while the setting is on. It is set again when the model changes, and every 30 seconds. `DockBadge` decides the label as a pure function.
- `LoginItemService` registers and unregisters the app with `SMAppService.mainApp`, and reports the state. It does nothing outside an application bundle.
- `DockIconService` sets the activation policy: a regular app with a Dock icon, or an accessory app without one, and the Dock badge.

### Launch options

`LaunchOptions.parse` reads the command-line arguments and the environment. An unknown option or a malformed value is reported on standard error and ignored, and the app still starts. Demo mode is requested by `--demo` or by `CUPO_DEMO=1`. `--data-dir <path>` chooses the data folder, and it is ignored in demo mode.

| Argument | Effect |
| --- | --- |
| `--demo` | Demo mode, with synthetic data in memory. |
| `--show overview` | Selects the Overview (the default). |
| `--show agent:<kind>` | Selects the first account of that kind. |
| `--show add` | Opens the editor in add mode. |
| `--show edit:<kind>` | Opens the editor for the first account of that kind. |
| `--show update:<kind>` | Opens the Update Usage sheet of the first account of that kind, when the kind is tracked by hand; otherwise nothing. |
| `--show new-agents` | Shows the New Agents Found sheet. In demo mode it offers GitHub Copilot and Windsurf. |
| `--show welcome` | Shows the welcome sheet. |
| `--show scan` | Shows the Agents on This Mac sheet of "Scan for Agents…", which lists the agents on this Mac that have no account yet. |
| `--show settings` or `--show settings:<tab>` | Opens Settings in a plain window. The tab is `general`, `menubar`, `notifications`, `privacy` or `about`. |
| `--show menubar` | Opens the menu bar popover’s contents in a plain window. |
| `--show gallery` | Opens the component gallery in a plain window. |
| `--show gallery:motion` | Opens the motion section of the component gallery on its own. |
| `--appearance light` or `dark` | Forces the appearance of the whole app. |
| `--window-size <width>x<height>` | Sets the main window’s content size. |
| `--background` | Runs without taking the focus: the app starts as an accessory, and each window it shows is ordered behind other applications’ windows and is never made key. Visual checks use it. |
| `--motion on` or `off` | Sets whether the app allows motion. `off` shows every view in its final state at once. The default is on. |
| `--data-dir <path>` | Keeps the data in this folder. |
| `--soak <seconds>` | Debug builds only, in demo mode: for the given number of seconds (1 to 3600), refreshes every enabled agent once a second and walks the main window through the Overview, each agent’s detail and the Add Agent gallery, so that a leak or a growth shows up. It reads and writes no file. |
| `--ui-selftest` | Debug builds only, with `--demo`: runs the interface self-test. It ignores `--background`. |
| `--selftest-report <path>` | Debug builds only: writes the JSON report of the self-test to this file. |

The kinds in `--show agent:<kind>`, `edit:<kind>` and `update:<kind>` are `claudeCode`, `codex`, `antigravity`, `geminiApp`, `geminiCLI`, `grokBuild`, `grokBot`, `openCode`, `gitHubCopilot` and `manual`. Routes are applied once the saved state has loaded. A route that names an agent the user does not have leaves the Overview selected. The welcome sheet is shown until onboarding is complete.

### UI self-test (debug builds only)

`UISelfTest` runs when a debug build starts with `--demo --ui-selftest`. It drives the app’s own windows and controls through ten steps: the Overview shows one card per demo agent; Add Agent adds a custom agent; the sidebar selection shows its detail; Edit renames it; Update Usage saves a changed window; Duplicate adds a row; Disable and Enable pause and resume; Delete asks first and removes on confirmation; the 24-hour and 12-hour clocks change the AM/PM marker; and a click on an agent in the menu bar selects it in the main window.

- Each step is reported as `passed`, `failed` or `inconclusive`. A step is inconclusive when another application held the focus while it ran, or when its precondition could not be met after its retries; the name of the application that held the focus is reported. A step is attempted again, up to three attempts in all, only when an attempt could not run with the focus held; an attempt that ran with the focus held is final. A step that depends on an inconclusive step is itself inconclusive.
- The JSON report is an array of `{step, status, detail}`, written with sorted keys, when `--selftest-report` names a file.
- The summary line reads, for example, "UI self-test: 8 passed, 0 failed, 2 inconclusive (focus was held by “Gemini”)."
- Exit status: 0 when every step passed, 1 when a step failed or no step ran, and 3 when no step failed but some were inconclusive.
- `Scripts/dev/selftest.sh` runs it against the debug build, lists the failed and inconclusive steps, and passes the exit status on. It shares the lock of the snapshot script. Its use is described in `CONTRIBUTING.md`.

### Commands and shortcuts

The menu commands and their shortcuts are: Add Agent (⌘N), Scan for Agents… (File menu, no shortcut), Overview (⌘1), Refresh All (⌘R), Refresh Selected (⇧⌘R), Edit (⌘E), Update Usage (⌘U, for a hand-maintained agent), Duplicate (⌘D) and Delete (⌘⌫). The agent commands need an agent in the focused window, and Refresh Selected needs that agent to be enabled. The editor’s Save is ⌘↩, and its Back to the gallery is ⌘[.

## 11. Testing

Three test targets use Swift Testing. Each suite is a `@Suite` of `@Test` functions, and assertions use `#expect` and `#require`.

- **Fakes.** `CupoTestSupport` holds the fakes: `FakeHTTPClient` (routes matched by URL fragment and method, with every request recorded), `InMemoryFileAccess` (files, directories and symbolic links in memory), `FakeKeychain` (items by service and account, with an error to simulate a failure), `FakeProcessRunner` (tools by name, with handlers for `run` and `converse`, and every invocation recorded) and `TestClock`. `TestEnvironment.make()` builds a `TestParts` value with a fixed home directory of `/Users/tester` and a fixed reference time, and `TestParts.environment` is the `ProviderEnvironment` built from them.
- **Rules of the suites.** Tests never touch the network, the real home directory, the real keychain or the system clock. Built-in provider tests inject a `ProviderEnvironment` built from fakes with a fixed `now`; their fixtures are the sanitized responses in `docs/fixtures/`, embedded as raw string literals. Separate declarative conformance slices use the checked-in `providers/conformance/` fixtures and fake or scripted HTTP clients. They also run offline and do not provide production provider reads. No test asserts on elapsed wall-clock time.
- **Live implementations** are tested with standard system tools that have predictable behaviour: `/bin/echo`, `/bin/cat`, `/bin/sleep` and `/bin/sh -c`, and the sandbox launcher `/usr/bin/sandbox-exec` for the confinement, on files in temporary folders. Their tests cover output capture, exit codes, stdin, timeouts, large output, conversations and the process group. `LiveHTTPClient` is tested through a stub `URLProtocol` registered on the injected configuration, so no request leaves the test. `LiveFileAccess` is tested in a temporary folder. The token ledger is tested with small limits in place of its defaults, so that a backlog takes several calls.
- **Failure paths** are covered for every provider: a missing file, malformed JSON, HTTP 401, 403, 429 and 500, an expired session, a value out of range, a reset time in the past, and a message that must not contain a token.
- **Persistence** is tested for every document: round trips, first-launch `nil`, quarantine copies, entry tolerance, history lines, compaction, legacy migration, retention and the cap, the folder lock, file modes, the default folder with `CUPO_DATA_DIR`, and concurrent appends that lose nothing.
- **Engine** tests use `InMemoryAppStorage`, scripted fake providers and the injected clock. They cover the first-launch discovery, the new-agent discovery, every account operation and its persistence, refresh success and each failure class, stale windows kept on failure, coalescing of concurrent refreshes, the read slots, scheduling with an advancing clock, history, notifications (including pace warnings), the token ledger, and deletion cleanup.
- **Presentation and view logic** are tested as pure functions: threshold and format boundaries, countdowns at their boundaries, date text across midnight and week boundaries with a pinned calendar and locale, forecasts for each outlook, ranking ties, token estimates and formats, the menu bar and Overview summaries, the reading states, and the demo data.

Run the suite with `Scripts/test.sh`, and a subset with `Scripts/test.sh --filter <Name>`.

## 12. Packaging

Cupo is assembled into an application bundle by scripts, because Xcode is not used. Resources are copied straight into `Contents/Resources`. The package does not use SwiftPM resource bundles or `Bundle.module`.

```
Resources/
  Info.plist                  the bundle’s property list; bundle.sh stamps the two version keys
  AppIcon.icns                generated by Scripts/make-icon.swift and kept in the repository
  en.lproj/Localizable.strings  a header comment only: the English strings are the keys
```

`Info.plist` names the bundle `Cupo` with the identifier `net.fnxlabs.cupo`, the executable `Cupo` and the icon `AppIcon`. It declares the application category, macOS 26 as the minimum system version, English as the only localization, high-resolution support, and no automatic or sudden termination. It has no sandbox entitlement: Cupo reads other tools’ sign-in files, which a sandboxed app cannot do, and it confines the tools it starts itself (section 3).

- `Scripts/env.sh` sets the toolchain. With only the Command Line Tools it selects the macOS 26 SDK, because the macOS 27 SDK declares `@State` as a macro whose plugin ships only with Xcode, and it passes the Swift Testing plugin path to `swift test`.
- `Scripts/build.sh` and `Scripts/test.sh` run `swift build` and `swift test` with those settings, with `CUPO_JOBS` parallel jobs (default 2).
- `Scripts/bundle.sh [--open]` builds the release binaries and assembles `build/Cupo.app` from scratch: the executable, `Info.plist` with `CFBundleShortVersionString` set from `CUPO_VERSION` (default `1.0.0`) and `CFBundleVersion` from `CUPO_BUILD` (default the current `YYYYMMDDHHMM`), `PkgInfo`, the icon and every `.lproj` folder. It copies `cupo-probe` to `build/cupo-probe`, signs the bundle ad hoc with the identifier `net.fnxlabs.cupo`, checks it and prints its size.
- `Scripts/check-bundle.sh <app>` verifies a bundle and fails with one line naming the first problem: the property list, the executable, the identifier, the icon, the `en.lproj` folder or the code signature.
- `Scripts/install.sh [--no-launch] [--skip-build]` builds and checks the bundle unless `--skip-build` reuses an existing one. It then quits only the copy of Cupo that it is about to replace, copies the new bundle with `ditto` into `${CUPO_INSTALL_DIR:-/Applications}` (or `~/Applications` when that folder is not writable), checks the copy before it replaces anything, sets the installed copy aside, moves the new copy into place, removes the old copy and opens the app unless `--no-launch` is given.
- The quit step finds the processes whose executable is the installed copy’s executable, by path, and no other process. It asks the app to quit through AppleScript only when that copy is the only process named Cupo, because the AppleScript address is the bundle identifier, which every copy shares. It then waits up to five seconds for those processes to exit, sends `SIGTERM` to exactly those processes if they remain, and waits up to five seconds more. If a process still runs, the script stops without changing the installed copy.
- `Scripts/make-icon.swift` draws `AppIcon.icns` with Core Graphics at every size the icon format needs, and writes the file with `iconutil`.
- `Scripts/dev/snapshot.sh` launches the debug build in background mode with the given arguments, saves one PNG per window with the helper `window-ids.swift` (compiled with `swiftc` into the build folder), and quits the instance it started. It refuses to run without `--demo` unless `CUPO_SNAPSHOT_ALLOW_LIVE=1` is set.
- `Scripts/dev/selftest.sh` builds nothing: it runs the debug build with `--demo --ui-selftest`, writes the report and passes on the exit status.

