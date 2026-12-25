# Providers

This is the reference for each provider: where its data lives, the exact requests, the response shapes, how they map to `QuotaWindow`s and which `ProviderError` each failure becomes. Each provider is a stateless `struct` that conforms to `UsageProvider` (`Sources/CupoCore/Contract/Provider.swift`). The code in `Sources/CupoProviders/` follows this document, and a change to a provider changes this document in the same change. Each response shape below is described from the sanitized response in `docs/fixtures/` that the section names, except the `retrieveUserQuota` shape, which is reconstructed from the Gemini CLI’s source and is marked as such in its section.

## Rules common to every provider

- A provider reaches the outside world only through `ProviderEnvironment`: `http`, `files`, `keychain`, `processes`, `now()`, `homeDirectory` and `expandingTilde(_:)`. It never uses `URLSession`, `FileManager`, `Process`, `Date()` or `NSHomeDirectory()`.
- Every HTTP request carries `User-Agent: <environment.userAgent>` (`Cupo/1.0 (macOS; personal usage monitor)`) and `Accept: application/json`. Cupo identifies itself honestly and never imitates another client.
- A provider contacts only its own hosts:

  | Provider | Hosts |
  | --- | --- |
  | Claude Code | `api.anthropic.com` |
  | Codex | `chatgpt.com` |
  | Gemini CLI | `oauth2.googleapis.com`, `cloudcode-pa.googleapis.com` |
  | Grok Build | `cli-chat-proxy.grok.com` |
  | GitHub Copilot | `api.github.com` (the token from `gh auth token`) |
  | OpenRouter | `openrouter.ai` (an API key from the keychain) |
  | DeepSeek | `api.deepseek.com` (an API key from the keychain) |
  | OpenCode | `openrouter.ai` (its key allowance), and its own database through the system `sqlite3` tool |
  | Moonshot AI | `api.moonshot.ai` |
  | SiliconFlow | `api.siliconflow.com` |
  | Synthetic | `api.synthetic.new` (an API key from the keychain) |
  | DeepInfra balance | `api.deepinfra.com` (an API key from the keychain) |
  | StepFun | `api.stepfun.com` (an API key from the keychain) |
  | Resemble AI | `app.resemble.ai` (an API key from the keychain) |
  | Vercel AI Gateway | `api.vercel.com` (an API key from the keychain) |
  | Z.AI GLM Coding Plan | `api.z.ai` (an API key from the keychain) |
  | Hyperbolic credit balance | `api.hyperbolic.ai` (an API key from the keychain) |
  | xAI prepaid credit | `management-api.x.ai` (an API key from the keychain) |
  | Novita AI balance | `api.novita.ai` (an API key from the keychain) |
  | Schema-1 catalogue (DeclarativeProvider) | the host written in each `providers/definitions/<id>.json` file. The key stays in the macOS keychain. These readers do not use browser cookies, passwords, or Anthropic, OpenAI, or xAI token refresh. |
  | Antigravity, Grok Bot, Gemini app, Custom | none |

- Redirects are refused, so a 3xx response is returned as it is and treated by the status rules below.
- The default HTTP status mapping applies unless a provider section states otherwise:

  | Status | Result |
  | --- | --- |
  | 200 | parse the body |
  | 401 | `.needsAuthentication` after the provider’s renewal procedure, if it has one |
  | 403 | `.unavailable` |
  | 429 | `.rateLimited(retryAfter: response.retryAfter)` |
  | 500–599 | `.network("<Provider> is temporarily unavailable.")` |
  | anything else | `.invalidResponse("<Provider> answered with an unexpected status (HTTP <code>).")` |

- A body that is not JSON, or lacks a field that a mapping requires, is `.invalidResponse("<Provider> sent a response Cupo could not read.")`.
- A session counts as expired when it expires within the next 60 seconds. A session whose expiry is not known is treated as valid, and the service decides.
- Paths: a provider’s default location is replaced by the account’s setting when one is set (see the table below). A leading `~` is expanded with `environment.expandingTilde`.
- Parse with `JSONValue` and `FlexibleDateParser`. Unknown fields are ignored, and a missing optional field never fails the reading.
- Percentages from providers are `[0, 100]`; divide by 100. A fraction that the provider reports as "remaining" is converted with `1 - remaining`.
- `detect(in:)` is offline and cheap. It checks that a file, a folder or a keychain item exists. It never performs a request, and it never launches a tool. The exceptions are the keychain checks of providers that read a sign-in or an API key from the macOS keychain, which run `/usr/bin/security` without printing the secret.
- Child processes are started in a process group of their own, at the working directory `/`. A timeout or a cancellation signals that group, so a helper that the tool started is stopped with it. Every child runs confined, as section "How Cupo runs other tools" describes.
- Each provider’s settings are read with `account.setting(ProviderSettingKey.<key>)`. A blank setting counts as not set.

  | Provider | Settings (`ProviderSettingKey`) | Used for |
  | --- | --- | --- |
  | Claude Code | `keychainService`, `credentialsPath`, `cliPath` | the keychain service name, a credentials file used instead of the keychain, and the `claude` executable for renewal |
  | Codex | `homePath`, `cliPath` | the folder with `auth.json` (default `~/.codex`), and the `codex` executable for renewal |
  | Antigravity | `cliPath` | the `agy` executable |
  | Gemini CLI | `homePath`, `cliPath` | the folder with `oauth_creds.json` (default `~/.gemini`), and the `gemini` executable, from which the CLI’s public OAuth client is read |
  | Grok Build | `homePath`, `cliPath` | the folder with `auth.json` (default `~/.grok`), and the `grok` executable for renewal |
  | Grok Bot | `supportPath` | the app’s data folder (default `~/Library/Application Support/Grok Bot`) |
  | OpenCode | `databasePath`, `keysFilePath`, `dailyTokenBudget`, `weeklyTokenBudget` | OpenCode’s database (default `~/.local/share/opencode/opencode.db`), a keys file read before OpenCode’s own sign-in file, and the two token budgets |
  | GitHub Copilot | `cliPath` | the `gh` executable that prints the token |
  | Moonshot AI | `keychainService` | the macOS keychain generic-password service name holding the Moonshot API key (default `Cupo Moonshot API key`) |
  | SiliconFlow | `keychainService` | the macOS keychain generic-password service name holding the SiliconFlow API key (default `Cupo SiliconFlow API key`) |
  | Synthetic | `keychainService` | the macOS keychain generic-password service name holding the Synthetic API key (default `Cupo Synthetic API key`) |
  | DeepInfra balance | `keychainService` | the macOS keychain generic-password service name holding the DeepInfra API key (default `Cupo DeepInfra API key`) |
  | StepFun | `keychainService` | the macOS keychain generic-password service name holding the StepFun API key (default `Cupo StepFun API key`) |
  | Resemble AI | `keychainService` | the macOS keychain generic-password service name holding the Resemble AI API key (default `Cupo Resemble AI API key`) |
  | Vercel AI Gateway | `keychainService` | the macOS keychain generic-password service name holding the Vercel AI Gateway API key (default `Cupo Vercel AI Gateway API key`) |
  | Z.AI GLM Coding Plan | `keychainService` | the macOS keychain generic-password service name holding the Z.AI API key (default `Cupo Z.AI API key`) |
  | Hyperbolic credit balance | `keychainService` | the macOS keychain generic-password service name holding the Hyperbolic API key (default `Cupo Hyperbolic API key`) |
  | xAI prepaid credit | `keychainService`, `teamID` | the macOS keychain generic-password service name holding the xAI management API key (default `Cupo xAI management API key`), and the xAI team ID used in the prepaid-balance request |
  | Novita AI balance | `keychainService` | the macOS keychain generic-password service name holding the Novita AI API key (default `Cupo Novita AI API key`) |
  | Gemini app, Custom | none | none |

- Standard window identities, used wherever a window is one of these. Every provider uses this one definition:

  | Window | `id` | `kind` | `title` | `duration` |
  | --- | --- | --- | --- | --- |
  | 5-hour | `five_hour` | `.fiveHour` | `5-hour window` | 18 000 |
  | Weekly | `weekly` | `.weekly` | `Weekly` | 604 800 |
  | Daily | `daily` | `.daily` | `Daily` | 86 400 |
  | Monthly | `monthly` | `.monthly` | `Monthly` | 2 592 000 |

- Standard notes, written with these exact strings so that they localize:
  - `Starts with your next request` for a window that has not started.
  - `Not applicable right now` for a disabled window.
  - `Not entered yet` and `Not updated since the last reset` for a hand-maintained window (section "Custom agent and `cupo-probe`").
  - `Reset since the last reading` is set by the contract’s projection and is not written by a provider.
- A window whose `reading` is not `current` has `usedFraction` 0, which means unknown and not "nothing used". Only the hand-maintained windows set a state other than `current`. Every other provider reports only current readings.
- Messages are complete English sentences ending with a period, built with `String(localized:)`. The wording below is part of the specification.
- Every failure of a provider maps to exactly one `ProviderError` case. The table of each provider lists the cases.

---

## Claude Code (`ClaudeCodeProvider`)

**Credentials**, in this order:

1. When `credentialsPath` is set, that file (with `~` expanded) is the only source for the account. A missing file → `.notInstalled("Claude Code is not signed in on this Mac.")`, and the keychain is not consulted.
2. Otherwise the keychain generic password of service `keychainService` (default `Claude Code-credentials`), account `nil`, read with `KeychainAccess`.
3. Otherwise, when the keychain has no such item, the file `~/.claude/.credentials.json`.
4. None of them → `.notInstalled("Claude Code is not signed in on this Mac.")`.

The secret is JSON (`fixtures/claude-keychain.json`). The reader uses `claudeAiOauth.accessToken` (required), `claudeAiOauth.expiresAt` (Unix **milliseconds**, optional), `claudeAiOauth.subscriptionType` and `claudeAiOauth.rateLimitTier`. A secret that is not JSON, or has no access token, is `.needsAuthentication("Claude Code is signed out. Open Claude Code to sign in.")`. A credentials file that exists but cannot be read is treated the same way.

**Renewal procedure.** Anthropic rotates refresh tokens, so Cupo never calls the token endpoint. Renewal runs the official CLI and reads the sign-in again:

1. The executable is the account’s `cliPath` setting, with `~` expanded, when that setting is set. Otherwise it is `processes.locate("claude")`. When neither exists, the procedure stops with step 4.
2. Run `<executable> -p /usage --output-format json --max-turns 1 --no-session-persistence` with a timeout of 45 seconds. In print mode the CLI answers `/usage` as a local command: it starts no agent turn and spends no quota, yet it renews its own session and saves it to the keychain, which `claude auth status` does not do. `--max-turns 1` bounds the cost should a later CLI version treat the text as a prompt, and `--no-session-persistence` keeps the run out of the user’s session history. Its output, exit code and any error are ignored. A configured path that does not exist simply fails to run, and the sign-in is still read again.
3. Read the credentials again, with the same rules as above. A read that fails is reported as it would be on a first read, such as a missing sign-in. A session that is still expired stops the procedure with step 4.
4. → `.needsAuthentication("Claude Code’s session has expired. Open Claude Code to renew it.")`.

The procedure runs at most once per `fetchUsage` call. It runs before the request when `expiresAt` says the session has expired, and after a 401.

**Request**: `GET https://api.anthropic.com/api/oauth/usage` with `Authorization: Bearer <accessToken>` and `anthropic-beta: oauth-2025-04-20`.

**Status overrides**:

- 200 → the mapping below.
- 401 → the renewal procedure, if it has not run in this call, and one retry. A second 401 → `.needsAuthentication("Claude Code’s session was rejected. Open Claude Code to sign in again.")`.
- 403 → `.unavailable("This Claude sign-in does not include usage access.")`.
- 429 → `.rateLimited(retryAfter:)`. 500–599 → `.network("Claude Code is temporarily unavailable.")`. Any other status → `.invalidResponse("Claude Code answered with an unexpected status (HTTP <code>).")`.

**Response** (`fixtures/claude-usage.json`, `-max-plan`, `-idle`, `-limits-only`). Each of these top-level members is an object of the form `{"utilization": <0–100>, "resets_at": <ISO 8601 or null>}`:

| Field | Window |
| --- | --- |
| `five_hour` | standard 5-hour |
| `seven_day` | standard weekly |
| `seven_day_opus` | id `weekly_opus`, `.weekly`, title `Weekly · Opus`, duration 604 800 |
| `seven_day_sonnet` | id `weekly_sonnet`, `.weekly`, title `Weekly · Sonnet`, duration 604 800 |

- A member that is `null`, missing, or has no numeric `utilization` produces no window. Every other top-level key is ignored. The service returns many experiment keys with code names, and none of them is shown.
- When `resets_at` is `null` and `utilization` is 0, the window carries the "Starts with your next request" note.
- The two model windows are mapped only when the named fields are read, which is when `limits` yields no window (see below).
- The `limits` array is read first. When it yields windows, they are the windows, in its order (`[{kind, group, percent, resets_at, scope}]`):
  - `kind == "session"` → the 5-hour window (id `five_hour`).
  - `kind == "weekly_all"` → the weekly window (id `weekly`).
  - Any other entry with `group == "weekly"` → id `weekly_<scope or kind>`, `.weekly`, title `Weekly · <scope or kind, in title case>`, duration 604 800.
  - An entry without a numeric `percent`, or in another group, is skipped. When two entries name the same window, the first one wins.
- Only when `limits` yields no window are the named fields read: `five_hour` and `seven_day` give the standard windows, and `seven_day_opus` and `seven_day_sonnet` give the model windows after them.
- No window at all → `.unavailable("This Claude account reports no usage limits.")`.

**Reading**: `source: .liveAPI`. `planName` comes from `subscriptionType`: `pro` → `Pro`, `max` → `Max 5×` when `rateLimitTier` contains `5x`, `Max 20×` when it contains `20x`, and `Max` otherwise; `team` → `Team`, `enterprise` → `Enterprise`, `free` → `Free`, and any other value with its first letter capitalized. When no `subscriptionType` is present the plan is `nil`. `accountLabel` is `nil`. Facts: when `extra_usage.is_enabled` is `true`, one fact `("Extra usage", <value>)`, whose value is `"<n>% of the monthly limit used"` when `extra_usage.utilization` is a non-negative number, and `"Enabled"` otherwise.

When `seven_day_breakdown.rows` has a product with a share above zero, one more fact, `Weekly usage by product`, lists those products in the order given, for example `Claude Code 60% · Chats 40%`. A share above zero that rounds to zero reads `<1%`. Products at zero are left out, and the fact is absent when no product used the week.

**Window note** (shown with the data-source note on the agent’s detail): the 5-hour window starts with the first request after the previous window has ended and resets five hours later; the weekly limit resets at a fixed time each week. The sign-in is kept alive by the renewal procedure above, which runs only when the session has expired.

**detect**: found when the keychain item `Claude Code-credentials` exists, or when `~/.claude/.credentials.json` exists. Found by keychain → `Signed in: credentials found in the keychain.`; found by file → `Signed in: credentials found in ~/.claude.`; otherwise `Claude Code is not signed in on this Mac.`. A keychain error counts as not found. The keychain check asks whether the item exists and does not read its value: `/usr/bin/security find-generic-password -s <service>` without `-w`, where exit status 0 means that the item exists and 44 that it does not.

---

## Codex (`CodexProvider`)

**Credentials**: `<home>/auth.json`, where `home` is `homePath` (default `~/.codex`). Fields used: `tokens.access_token`, `tokens.account_id` and `OPENAI_API_KEY`. A missing file → `.notInstalled("Codex is not signed in on this Mac.")`. A file that exists but is not a JSON object → `.invalidResponse("Codex sent a response Cupo could not read.")`.

- No access token and a non-empty `OPENAI_API_KEY` → `.unavailable("Codex is signed in with an API key. Usage windows exist only for ChatGPT plans.")`.
- No access token and no API key → `.needsAuthentication("Codex is signed out. Run `codex login`.")`.

**Request**: `GET https://chatgpt.com/backend-api/wham/usage` with `Authorization: Bearer <access_token>` and, when the file has one, `chatgpt-account-id: <account_id>`.

**Status overrides**: 200 → the mapping below. 401 or 403 → the CLI bridge below, which is the only renewal Cupo performs, because OpenAI rotates refresh tokens. 429 → `.rateLimited(retryAfter:)`. 500–599 → `.network("Codex is temporarily unavailable.")`. Any other status → `.invalidResponse("Codex answered with an unexpected status (HTTP <code>).")`.

**Response** (`fixtures/codex-wham-usage.json`): `rate_limit.primary_window` and `rate_limit.secondary_window`, each `{used_percent, limit_window_seconds, reset_at, reset_after_seconds}`. `reset_at` is Unix seconds; when it is absent, `now + reset_after_seconds` is used.

Each window is classified by `limit_window_seconds`, not by position:

- 18 000 → standard 5-hour.
- 604 800 → standard weekly.
- 86 400 → standard daily.
- Anything else → id `window_<seconds>`, `.custom`, title `<n>-hour window`, or `<n>-day window` when the length is a whole number of days, and the duration as given.

When `limit_window_seconds` is missing or not positive, the primary window is taken as 5-hour and the secondary as weekly. A window object that is `null` or has no numeric `used_percent` is skipped. When two windows classify to the same id, the window whose length the response stated replaces the one whose length was assumed; otherwise the first one wins. `rate_limit` missing or no window → `.unavailable("This ChatGPT plan reports no Codex limits.")`.

A window with nothing used (`used_percent` at most 0) whose reset lies within 60 seconds of one whole window after now has not started. Its `resetsAt` is `nil` and its note is `Starts with your next request`, because the reset that Codex reports for such a window moves with every refresh. Both mappers, HTTP and app-server, apply this rule through one classifier.

`planName` is `plan_type` with its first letter capitalized and the rest in lower case (`plus` → `Plus`). `accountLabel` is `email`. Facts: `("Limit resets available", "<n>")` when `rate_limit_reset_credits.available_count` is above zero; `("Credits", "Unlimited")` when `credits.unlimited` is `true`, and otherwise `("Credits", "<balance>")` when `credits.has_credits` is `true` and a balance is present. `source: .liveAPI`.

**CLI bridge** (the official CLI renews its own session):

- Executable: `account.setting(cliPath)` with `~` expanded when set, otherwise `processes.locate("codex")`. When neither exists → `.needsAuthentication("Codex’s session has expired. Run `codex` to renew it.")`.
- **Default profile** (no `homePath`, or a `homePath` that names `~/.codex` in any spelling): the executable runs directly with the argument `app-server`.
- **Second profile** (a `homePath` naming any other folder): the program `/usr/bin/env` runs with the arguments `CODEX_HOME=<home path> <executable path> app-server`. The CLI reads and renews that profile for this one run. When the executable is missing for this form, the call fails with the sentence above, because `/usr/bin/env` would otherwise start and exit without an error that Cupo could read.
- The child’s environment never carries `CODEX_HOME` from Cupo’s own environment, so the default profile’s run cannot answer for another profile.
- The call is `processes.converse(executable:arguments:stdinLines:timeout: 30, isComplete:)` with these three lines:

```
{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"clientInfo":{"name":"cupo","title":"Cupo","version":"1.0"}}}
{"jsonrpc":"2.0","method":"initialized"}
{"jsonrpc":"2.0","id":1,"method":"account/rateLimits/read"}
```

`isComplete` is `true` for a line that parses as JSON with the number `1` as its `id`. The output is newline-delimited JSON (`fixtures/codex-appserver.jsonl`). Notifications and other ids are ignored. Every line is searched, not only the last one.

- A failure to start the executable → `.needsAuthentication("Codex’s session has expired. Run `codex` to renew it.")`.
- In the `id == 1` line, an `error` member → `.needsAuthentication("Codex could not report its limits. Run `codex login`.")`.
- Otherwise `result.rateLimits.primary` and `.secondary`, each `{usedPercent, windowDurationMins, resetsAt}`. The length is minutes × 60, and the windows are classified as above. `result.rateLimits.planType` and `result.rateLimitResetCredits.availableCount` give the plan and the "Limit resets available" fact. A result without `rateLimits` windows → `.unavailable("This ChatGPT plan reports no Codex limits.")`.
- No line with id `1` → `.network("Codex did not answer in time.")`. `source: .cliBridge`.

**Window note** (shown with the data-source note on the agent’s detail): the 5-hour window starts with the first request after the previous one has ended, and resets five hours later. The weekly limit runs for seven days from its own start.

**detect**: found when `~/.codex/auth.json` exists (the default home, whatever `homePath` says). It reads no content and starts no process. Found → `Signed in: credentials found in ~/.codex.`; otherwise `Codex is not signed in on this Mac.`.

---

## Antigravity (`AntigravityProvider`)

Cupo never reads Antigravity’s token. The official CLI answers `/usage` in print mode, without starting an agent turn or spending quota.

**Executable**: `account.setting(cliPath)` with `~` expanded, or `processes.locate("agy")`. Neither → `.notInstalled("The Antigravity CLI (agy) was not found on this Mac.")`.

**Run**: `agy -p /usage --output-format json`, with no stdin and a timeout of 45 seconds.

- A tool that cannot start → `.notInstalled("The Antigravity CLI (agy) was not found on this Mac.")`.
- A timeout → `.network("Antigravity is temporarily unavailable.")`.
- Any other failure to run → `.invalidResponse("The Antigravity CLI returned an answer Cupo could not read.")`.

**Output** (`fixtures/antigravity-usage.json`): one JSON object on stdout. The text from the first `{` to the last `}` is parsed. The document is accepted when the exit code is 0, the object parses, `status == "SUCCESS"` and `command.data.groups` is an array. Otherwise: when stdout or stderr contains, case-insensitively, `not logged in`, `sign in` or `login` → `.needsAuthentication("Antigravity is signed out. Open Antigravity or run `agy` to sign in.")`; otherwise `.invalidResponse("The Antigravity CLI returned an answer Cupo could not read.")`.

Each group has `name`, `description` and `buckets`. Each bucket has `id`, `name`, `window` (`"5h"`, `"weekly"`, `"daily"` or another value), `remaining_fraction`, optional `reset_time` and optional `disabled`. One `QuotaWindow` per bucket with a numeric `remaining_fraction`:

- `window == "5h"` → kind `.fiveHour`, title `5-hour window`, duration 18 000. `"weekly"` → `.weekly`, `Weekly`, 604 800. `"daily"` → `.daily`, `Daily`, 86 400. Anything else → `.custom`, with the bucket’s `name` as the title and no duration.
- `id` is the bucket’s `id`, or `<group name>-<window>` when there is none. `group` is the group’s `name`.
- `usedFraction = 1 - remaining_fraction`. `resetsAt` comes from `reset_time`.
- `disabled == true` → `isDisabled = true` and the note "Not applicable right now". A disabled window is not also given the not-started note.
- An unused 5-hour or weekly window reports a `reset_time` about one window after `now`, and that time slides forward on every call. When the kind is `.fiveHour` or `.weekly`, `remaining_fraction >= 0.9999` and `reset_time` lies within 120 seconds of `now` plus the window’s length, the window has not started: `resetsAt = nil` and the note "Starts with your next request". No fixture has an unused weekly bucket, so the weekly rule rests on the 5-hour evidence.

No window → `.unavailable("Antigravity reported no quota for this account.")`.

**Facts**: for each group whose `description` begins with `Models within this group: `, one fact `(<group name>, "<the models>")`. `planName` and `accountLabel` are `nil`. `source: .cliBridge`.

**detect**: found when the executable can be located. The CLI is not launched → `The Antigravity CLI (agy) is installed on this Mac.`; otherwise `The Antigravity CLI (agy) was not found on this Mac.`.

---

## Gemini app (`GeminiAppProvider`)

Google offers no way for another app to read the usage of the Gemini app’s chat, so nothing is read, requested or launched. The user enters the windows from the Usage Limits page of Gemini, and Cupo keeps the reset schedule, as for the custom agent (section "Custom agent and `cupo-probe`").

- **Windows**: created with the account. Two hand-maintained windows, `5-hour window` and `Weekly`, whose usage is not entered yet, and whose first reset is one period from the time of creation. They can be renamed, changed and added to in the editor.
- **Reading**: `ManualUsageMapper` with the account’s windows, `source: .manual`. With no window → `.unavailable("Add at least one window to this agent.")`.
- **Usage page**: `https://gemini.google.com/usage`, opened by "Open Usage Limits" in the editor and in the Update Usage sheet, and only when the user chooses it.
- **Window note** (shown with the data-source note on the agent’s detail): Gemini’s chat limit refreshes every five hours until the weekly limit is reached. These limits are separate from Antigravity’s agent limits.
- **detect**: found when `/Applications/Gemini.app` or `~/Applications/Gemini.app` exists. The app is not opened. Found → `The Gemini app is installed on this Mac.`; otherwise `The Gemini app was not found on this Mac.`.

---

## Gemini CLI (`GeminiCLIProvider`)

`home` is `homePath`, default `~/.gemini`.

1. If `<home>/settings.json` exists and `security.auth.selectedType` is a string other than `oauth-personal` (a blank string counts) → `.unavailable("Gemini CLI is set up for API-key or Vertex AI access, which has no account quota to show.")`. A missing or unreadable settings file names no type and is ignored.
2. `<home>/oauth_creds.json` (`fixtures/gemini-oauth-creds.json`) is missing → `.notInstalled("Gemini CLI is not signed in with a Google account on this Mac.")`. A file that is not a JSON object → `.invalidResponse("Gemini CLI sent a response Cupo could not read.")`. Fields: `access_token`, `refresh_token`, `expiry_date` (Unix **milliseconds**, or ISO 8601 text).

**Access token.** The stored `access_token` is used while it does not expire within 60 seconds. Otherwise it is renewed **in memory**. This is the single exception to the rule that Cupo never calls a token endpoint: Google does not rotate the refresh token of an installed application, so the CLI’s stored session is unaffected. The renewed token is never written anywhere.

- The CLI’s public OAuth client is read from the CLI’s own files at run time, because Cupo does not contain it. The executable is `account.setting(cliPath)` with `~` expanded, or `processes.locate("gemini")`. Its symbolic links are resolved with `files.resolvingSymlinks(in:)`, and the folder of the resolved file is searched first. Its direct children whose names end in `.js` are read in name order, and the first that contains both `OAUTH_CLIENT_ID = "<value>"` and `OAUTH_CLIENT_SECRET = "<value>"` supplies the client. If none does, `<that folder>/../node_modules/@google/gemini-cli-core/dist/src/code_assist/oauth2.js` is searched.
- The files can be about 20 MB. The reader searches the raw bytes for each marker and takes the text up to the next double quote, which must lie within 512 bytes. It never decodes a whole file as text or runs a regular expression over it.
- When no executable, no client or no `refresh_token` is found → `.needsAuthentication("Gemini CLI’s session has expired. Run `gemini` once to renew it.")`.
- `POST https://oauth2.googleapis.com/token`, with `Content-Type: application/x-www-form-urlencoded`, `Accept: application/json` and the body `grant_type=refresh_token&client_id=<id>&client_secret=<secret>&refresh_token=<token>`, each value percent-encoded.
  - 200 → `access_token` from the response (`fixtures/gemini-token-refresh.json`). A 200 without a non-blank `access_token` → `.invalidResponse("Gemini CLI sent a response Cupo could not read.")`.
  - **400 or 403** → `.needsAuthentication("Gemini CLI’s Google sign-in has expired. Run `gemini` and sign in again.")`. Google answers 403 when it refuses the sign-in, which means the same as a rejected refresh token. For this endpoint a 403 is not a missing license.
  - **401** → the same `.needsAuthentication` sentence, through the status rules of the Code Assist requests.
  - 429 → `.rateLimited(retryAfter:)`. 500–599 → `.network("Gemini CLI is temporarily unavailable.")`. Any other status → `.invalidResponse("Gemini CLI answered with an unexpected status (HTTP <code>).")`.

**Requests** (both `POST`, `Content-Type: application/json`, `Accept: application/json`, `Authorization: Bearer <token>`):

1. `https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist`, with the body `{"metadata":{"ideType":"IDE_UNSPECIFIED","platform":"PLATFORM_UNSPECIFIED","pluginType":"GEMINI"}}` (`fixtures/gemini-load-code-assist.json`, `-no-tier.json`). The reader uses `currentTier.name`, `paidTier.name` and `cloudaicompanionProject`, which is a string or an object whose `id` is the string.
   - No `currentTier` → `.unavailable("This Google account has no active Gemini CLI plan. Run `gemini` to finish setting it up.")`.
   - No project → `.unavailable("Gemini CLI has no project for this account. Run `gemini` to finish setting it up.")`.
   - Cupo never calls an onboarding endpoint.
2. `https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuota`, with the body `{"project":"<project>"}` (`fixtures/gemini-retrieve-user-quota.json`; reconstructed from the CLI’s source, not captured live). A 403 → `.unavailable("Google reports no Gemini CLI license for this account.")` (`fixtures/gemini-403-no-license.json`).

A 401 on either request renews the access token and repeats that request, when this fetch has not renewed the token already. A 401 that remains → `.needsAuthentication("Gemini CLI’s Google sign-in has expired. Run `gemini` and sign in again.")`.

**Mapping**: `buckets[]`, each `{modelId, remainingFraction?, resetTime?, remainingAmount?, tokenType?}`.

- A bucket without a `modelId` is skipped. A bucket with a `resetTime` but no `remainingFraction` is fully used, because the service omits zero values. A bucket with neither is skipped.
- The remaining fraction is clamped to `[0, 1]`. Buckets with the same remaining fraction, rounded to four decimals, and the same `resetTime` share a limit and become **one** window, in order of first appearance:
  - `id` = `model:<alphabetically first modelId of the group>`. When two windows would have the same id, the later one gets `#2`, `#3` and so on.
  - `title` = the prettified model names joined with `, ` when there are one or two, otherwise `<first name> + <n> more`. Prettify splits `gemini-2.5-pro` at its hyphens, capitalizes the alphabetic words and keeps the numbers, giving `Gemini 2.5 Pro`.
  - `kind` = `.daily` with duration 86 400 when `resetTime` is at most 26 hours after `now`; otherwise `.custom` with no duration.
  - `usedFraction = 1 - remainingFraction`. `resetsAt` comes from `resetTime`.

No window → `.unavailable("Gemini CLI reported no quota for this account.")`. `planName = paidTier.name` when present, otherwise `currentTier.name`. `accountLabel` is the `active` string of `<home>/google_accounts.json` when that file exists. `source: .liveAPI`.

**detect**: found when `<home>/oauth_creds.json` exists. Found → `Signed in with a Google account: credentials found in ~/.gemini.`; otherwise `Gemini CLI is not signed in with a Google account on this Mac.`.

---

## Grok Build (`GrokBuildProvider`)

`home` is `homePath`, default `~/.grok`.

**Credentials**: `<home>/auth.json` (`fixtures/grok-auth.json`), an object whose values are sign-in entries keyed by `<issuer>::<client id>`. A missing file → `.notInstalled("Grok Build is not signed in on this Mac.")`. A file that is not a JSON object → `.invalidResponse("Grok Build sent a response Cupo could not read.")`.

Among the values that are objects with a non-empty string `key`, the entry with the latest `expires_at` is used. An entry without an expiry ranks below every dated one. Ties keep the entry whose key sorts first. No usable entry → `.needsAuthentication("Grok Build is signed out. Run `grok login`.")`. The `key` is the bearer token, and `email` is the account label.

An entry expires when `expires_at` is within 60 seconds of now.

**Renewal procedure** (xAI rotates refresh tokens, so Cupo never refreshes the session itself):

1. The executable is `account.setting(cliPath)` with `~` expanded, or `processes.locate("grok")`.
2. When it exists, run `<executable> models` with a timeout of 30 seconds. Its output, exit code and any error are ignored.
3. Read `auth.json` again. A usable entry that has not expired is the renewed session.
4. Otherwise → `.needsAuthentication("Grok Build’s session has expired. Run `grok` to renew it.")`.

The procedure runs at most once per `fetchUsage` call. It runs before the request when the session has expired, and after a 401.

**Request**: `GET https://cli-chat-proxy.grok.com/v1/billing?format=credits` with `Authorization: Bearer <key>`.

**Status overrides**: 401 → the renewal procedure, if it has not run in this call, and one retry. A second 401 → `.needsAuthentication("Grok Build’s session was rejected. Run `grok login`.")`. 403 → `.unavailable("This Grok account has no Grok Build usage to report.")`. 429 → `.rateLimited(retryAfter:)`. 500–599 → `.network("Grok Build is temporarily unavailable.")`. Any other status → `.invalidResponse("Grok Build answered with an unexpected status (HTTP <code>).")`.

**Response** (`fixtures/grok-billing.json`, `-partial.json`), under `config`:

- `creditUsagePercent` (0–100) is required. An absent or `null` value → `.unavailable("Grok reported no credit usage for this account.")`. A value that is not a number → `.invalidResponse("Grok Build sent a response Cupo could not read.")`.
- `currentPeriod {type, start, end}`, with `billingPeriodStart` and `billingPeriodEnd` as fallbacks for each date.
- `productUsage [{product, usagePercent?}]` and `isUnifiedBillingUser`.

One window: `usedFraction = creditUsagePercent / 100` and `resetsAt = end`. Its duration is the measured length, `end - start`, when both dates are known and the end is later; otherwise the length of the standard window. The kind comes from `currentPeriod.type`: a type containing `WEEKLY` is the standard weekly window, `MONTHLY` the standard monthly and `DAILY` the standard daily. Any other type is classified by the measured length: 6 to 8 days is weekly and 27 to 32 days is monthly. Anything else is the custom window with id `period`, kind `.custom` and title `Billing period`.

**Facts**: `("Usage by product", "Grok Build 98% · Grok Tasks 2%")` from the `productUsage` entries whose `usagePercent` is above zero, highest first, with equal shares kept in the order sent. Product names are split at their capital letters, so `GrokBuild` becomes `Grok Build`. Shares are whole numbers, and a share above zero that rounds to zero reads `<1%`. The fact is omitted when no product qualifies. When `isUnifiedBillingUser` is `true`, one more fact: `("Billing", "Shared with your other Grok products")`.

`planName`: `<home>/settings_cache.json` holds a `payload` member that is a **string** containing JSON. The reader parses that string and takes `settings.subscription_tier_display` (`fixtures/grok-settings-cache.json`). Any failure, or a blank name, gives `nil`. `source: .liveAPI`.

**detect**: found when `<home>/auth.json` exists in the default home. The file is not read. Found → `Signed in: credentials found in ~/.grok.`; otherwise `Grok Build is not signed in on this Mac.`.

---

## Grok Bot (`GrokBotProvider`)

No network request and no helper process. The Grok Bot desktop app keeps a small usage cache on disk, and Cupo reads it.

**Folder**: `supportPath` (default `~/Library/Application Support/Grok Bot`), and the cache lives in `<support>/sand-client-persistence/`. A missing folder → `.notInstalled("Grok Bot has not stored any data on this Mac.")`.

Each file in the folder is either a legacy `<base32>.blob` (where `<base32>` is the lower-case, unpadded RFC 4648 Base32 encoding of a UTF-8 key such as `sand.client.slice.account.grok%7Cuser_abc123.weekly-usage.cache`, and the body is raw JSON) or a Grok Bot 1.15.0+ `<hash>.kblob` (whose first line is a JSON-encoded UTF-8 string key followed by `\n` or `\r\n` and the JSON payload). `.blob` names are decoded with `Base32.decode`, and `.kblob` files have only a bounded prefix (4 KiB) read to decode line 1 so large transcript blobs are never loaded into memory. Entries whose keys end in `.weekly-usage.cache` are candidates across both formats, and the one with the newest modification date is read. Files whose names or headers do not decode are ignored. Equal dates are settled by the key, then by the file name. No candidate → `.unavailable("Grok Bot has not recorded a usage reading yet. Open Grok Bot once.")`. A folder that cannot be listed → `.invalidResponse("Grok Bot’s usage cache could not be read.")`.

**Content** (`fixtures/grokbot-weekly-usage.json`):

- `value.kind` must be `"present"`. Any other value → the same `.unavailable` sentence.
- `value.reading.usage.percentUsed` (0–100) is required. Unreadable JSON, or a missing `percentUsed` → `.invalidResponse("Grok Bot’s usage cache could not be read.")`.
- `value.reading.usage.nextResetMs` (Unix milliseconds, or text holding a number, or ISO 8601 text), and `value.reading.usage.grokPlanLabel`. `value.reading.readAtMs` is the time the data was read.
- An instant that is not after the Unix epoch, or lies after the year 9999, is treated as absent.

One standard weekly window: `usedFraction = percentUsed / 100`, `resetsAt` from `nextResetMs`, duration 604 800. `planName = grokPlanLabel`. `dataAsOf` from `readAtMs`. `source: .localCache`. No facts.

A reset time that has already passed is kept as the file states it. The interface projects the window (`QuotaWindow.projected(at:)`); the provider reports what the file says.

**detect**: found when the `sand-client-persistence` folder of the default support folder exists. The folder is not listed, and nothing is read. Found → `Grok Bot’s usage cache folder is present on this Mac.`; otherwise `Grok Bot has not stored any data on this Mac.`. A `supportPath` setting does not change detection.

To build a fixture file name in a test, Base32-encode the key in the test with a short helper. Do not hard-code a real user identifier.

---

## OpenCode (`OpenCodeProvider`)

OpenCode is a command-line agent. It sets no usage windows of its own, so the reading reports what OpenCode recorded on this Mac, the allowance of the OpenRouter key it runs with when a key is saved and OpenCode used one of its models today, and the daily or weekly token budgets that the user sets. Nothing is requested from OpenCode’s own services.

**Database.** `databasePath` (with `~` expanded), or `~/.local/share/opencode/opencode.db`. Detection checks only the default path, and a `databasePath` setting does not change it.

- Missing database → `.notInstalled("OpenCode has not stored any sessions on this Mac.")`.
- Detect: the default database exists → `OpenCode’s database was found on this Mac.`; otherwise `OpenCode has not stored any sessions on this Mac.`.

**Query.** The system tool runs with the arguments `-readonly -json <database path> <statement>` (`/usr/bin/sqlite3`) and a timeout of 20 seconds, with no stdin. Cupo never opens the database file itself. A tool that cannot be started → `.notInstalled` with the runner’s sentence; a timeout → `.network("sqlite3 did not finish in time.")`. A non-zero exit status, or an answer that is not a JSON array of at most one row → `.invalidResponse("OpenCode’s database could not be read.")`. An empty answer is zero usage.

The statement reads the `message` table, only the rows whose `data` is valid JSON and whose `time_created` lies within the earliest of the three periods below. It sums, for each period, only the assistant messages (`$.role = 'assistant'`), with the `$.tokens.input`, `$.tokens.output`, `$.tokens.cache.read` and `$.tokens.cache.write` fields (a missing field counts as zero) and the `$.cost` field. Each period yields seven columns: the tokens (input + output + cache read + cache write), the input, output, cache read and cache write tokens, the cost and the message count. A column that is missing or not a non-negative number is unreadable. The statement also counts, as `openrouter_today`, the assistant messages of today whose provider is `openrouter`; that column is read the same way.

**Periods** (from one clock reading, in the calendar of the app):

- the last five hours (`now − 5 h`);
- today, from the start of the calendar day that contains `now`;
- this week, from the start of the calendar week that contains `now`.

**Key.** The OpenRouter key is the value of `OPENROUTER_API_KEY`. The sources are read in this order, and the first source that **holds a key** is used. A source that is missing, cannot be read, or holds no key is passed over:

1. the account’s `keysFilePath` setting, when set;
2. `~/.config/opencode/keys.env`;
3. `~/.local/share/opencode/auth.json`, the entry `openrouter` when its `type` is `api` and its `key` is not blank.

An env-style file has lines of `NAME=value`. An optional `export` may precede the name, a value may be in single or double quotes, and a `#` that begins a line or follows white space starts a comment. The last assignment of the name in a file decides the file: an empty last assignment leaves no key in that file. A file larger than 1 MiB holds no key. Without a key, no OpenRouter request is made and no OpenRouter fact or window is produced.

**OpenRouter request.** `GET https://openrouter.ai/api/v1/key`, with `Authorization: Bearer <key>`, `Accept: application/json` and the Cupo user agent. The answer:

- 200 with a body whose `data` is an object → the allowance (below);
- 401 or 403 → rejected;
- any other status, a body without `data`, or a failed request → unreachable. A failed request is never a thrown error, so it cannot fail the reading.

The allowance reads `data.free_model_daily_requests` (`limit`, `used`, `remaining`), `data.effective_budget` (`limit_usd`, `spend_usd`, `remaining_usd`, `reset_interval`, `resets_at`) and `data.is_free_tier`. A figure that is missing or unreadable is left out, and the window or fact that needs it is left out too.

**Windows.** In this order, each only when its figures allow it. The two OpenRouter windows also need `openrouter_today` to be above zero: a saved key alone does not add them.

- `openrouter_free_daily`: "OpenRouter free requests", kind `.daily`, used = `used ÷ limit` (or `(limit − remaining) ÷ limit`), resets at the next midnight UTC, duration 86 400, note "<left> of <limit> requests left today". Only with a limit above zero.
- `openrouter_budget`: "OpenRouter budget", kind from `reset_interval` (`daily`, `weekly` or `monthly`; any other value is `.custom`), used = `spend ÷ limit_usd`, resets at `resets_at`, duration of that kind, note "$<left> of $<limit> left". Only with a limit above zero.
- `budget_daily`: "Daily token budget", kind `.daily`, used = the tokens of today, resets at the next local midnight. The remainder is exact: `tokensLeftIsExact` is `true`, and `estimatedTokensLeft` is the budget less the tokens used, never below zero.
- `budget_weekly`: "Weekly token budget", kind `.weekly`, used = the tokens of this week, resets at the end of the calendar week. Exact in the same way.

Only the two budget windows set `tokensLeftIsExact`; no other window does. Each token budget is a number with an optional suffix `k` (thousand), `M` (million) or `B` (billion), in either case: `250k`, `5M`, `1.5m`. Spaces, commas and underscores are ignored, and the number may not end in a period. A blank or zero budget means no budget. A text that names no number is unreadable, and then a fact states it. The largest budget is 9 × 10¹⁵ tokens.

**Facts**, in this order:

- `Last 5 hours`, `Today` and `This week`: the tokens of the period, as `<n> tokens`, followed by ` · $<cost>` when the cost is above zero. Dollars have two decimals.
- `OpenRouter plan`: `Free tier` or `Paid`, when the key answered with an allowance that says whether it is free. Without a key, nothing. A rejected key gives `OpenRouter`: `The saved key was rejected.`; an unreachable one gives `OpenRouter`: `Not reachable right now.`.
- `Daily token budget` and `Weekly token budget`: `Could not be read as a number of tokens.`, for a budget text that cannot be read.

`planName` and `accountLabel` are `nil`. `source: .localCache`. The sign-in hint is "Run `opencode` once so that it creates its database."

---

## GitHub Copilot (`GitHubCopilotProvider`)

The sign-in is the one of the GitHub CLI (`gh`). Cupo asks `gh` for the token of the account that it is signed in to, uses the token for one request and keeps it nowhere else. Cupo never renews the token itself.

**Token.** The executable is the account’s `cliPath` setting, with `~` expanded, or else `processes.locate("gh")`. Cupo runs `gh auth token` with a timeout of 10 seconds and no stdin. The token is the first line of a run that exits with status 0, when that line is not empty and contains no white space. Any other result, a timeout included, is `.needsAuthentication` with the sign-in hint "Install the GitHub CLI and run `gh auth login`." A tool that cannot be started is `.notInstalled("The GitHub CLI is not installed on this Mac.")`.

**Request**: `GET https://api.github.com/copilot_internal/user`, with `Authorization: token <token>`, `Accept: application/json` and the Cupo user agent.

**Status overrides**: 200 → the mapping below. 401 → `.needsAuthentication` with the sign-in hint. 403 or 404 → `.unavailable("This GitHub account has no Copilot access.")`. 429 → `.rateLimited(retryAfter:)`. 500–599 → `.network("GitHub Copilot is temporarily unavailable.")`. Any other status → `.invalidResponse("GitHub answered with an unexpected status (HTTP <code>).")`. A body that is not a JSON object, or that has no `quota_snapshots` object → `.invalidResponse("GitHub sent a response Cupo could not read.")`.

**Windows.** One monthly window for each entry of `quota_snapshots` that limits something. The entries come in this order: `premium_interactions` ("Premium requests"), `chat` ("Chat messages") and `completions` ("Completions"), then the other entries sorted by key, titled from their key (`code_review` becomes "Code Review"; a key without a letter becomes "Unnamed allowance"). An entry limits something when it is not `unlimited`, when `has_quota` is not `false`, and when its `entitlement` is above zero. Any other entry makes no window, and neither does an entry without a usage figure. The window has the key as its id and kind `.monthly`. Its `usedFraction` is `1 − percent_remaining / 100`, or `1 − remaining / entitlement` when `percent_remaining` is missing. Its note is "<left> of <entitlement> left", built from `remaining` and `entitlement`, both rounded to whole numbers and not grouped (`125 of 200 left`), and it is absent when `remaining` is missing.

**Reset.** `resetsAt` is `quota_reset_date_utc`, or else `quota_reset_date` at 00:00 UTC. `duration` is the length of the calendar month (UTC) that ends at that instant, 28 to 31 days.

**Facts.** When no entry limits anything, the plan has no windows and one fact, `Allowances`, reads "Unlimited on this plan" when an entry is unlimited, and "None on this plan" otherwise.

**Plan and account.** `copilot_plan` in sentence case, with underscores read as spaces (`individual` becomes `Individual`), and "Free" appended when `access_type_sku` contains `free`. `accountLabel` is `login`. `source: .liveAPI`.

**detect**: found when `gh` can be located → "The GitHub CLI is installed. Cupo asks it for your sign-in when it reads Copilot."; otherwise "The GitHub CLI is not installed on this Mac." Nothing is run during detection.

**Fixtures**: `docs/fixtures/gitHubCopilot/` holds `user-free.json`, the sanitized answer of the owner’s account, and `user-premium.json`, `user-unlimited.json` and `no-access.json`, written to the same shape for the other cases, with `gh-auth-token.txt` for the token.



## OpenRouter (`OpenRouterProvider`, experimental)

**Key.** Read from the macOS keychain under the account’s `keychainService` setting (default `Cupo OpenRouter API key`), falling back to the OpenCode key sources. A missing key → `.notInstalled("OpenRouter needs an API key. Save one in the keychain to use this agent.")`.

**Requests**: `GET https://openrouter.ai/api/v1/key` and `GET https://openrouter.ai/api/v1/credits`, with `Authorization: Bearer <key>`.

**Status overrides**: 200 → the mapping below. 401 → `.needsAuthentication("OpenRouter rejected this API key. Check the key and try again.")`. 403 → `.unavailable("This OpenRouter account has no usage to report.")`. 429 → `.rateLimited(retryAfter:)`. 500–599 → `.network("OpenRouter is temporarily unavailable.")`. Any other status → `.invalidResponse("OpenRouter answered with an unexpected status (HTTP <code>).")`. A body without a `data` object → `.invalidResponse("OpenRouter sent a response Cupo could not read.")`.

The credits request is best-effort: a failure, a non-200 status or an unreadable body yields no "Balance" fact and does not fail the reading.

**Windows.** The key’s spending limit becomes one window with id `key-limit` when `limit` is above zero. A missing, non-finite, zero or negative `limit` means no window. `usedFraction` is `1 - limit_remaining / limit`, clamped to `[0, 1]`; when `limit_remaining` is missing, `usage / limit` is used instead, and `0` when neither is present. `remaining > limit` and negative `remaining` are clamped through `usedFraction`. Its kind is daily, weekly or monthly from `limit_reset` (`daily`, `weekly`, `monthly`); any other value or a missing value defaults to monthly. Its note is "<remaining> of <limit> USD left" when `limit_remaining` is present, clamped to the limit and never below zero. `resetsAt` is `nil`.

**Facts**, in this order: "Used this month (UTC)" from `usage_monthly`; "Used in total" from `usage`; "Limit reset" from `limit_reset`, with its first letter capitalized; "Balance" from the credits endpoint, as the credit left in dollars.

**detect**: found when a key exists in the keychain or an OpenCode key source.

Both providers are experimental: their endpoints are undocumented and the mappings have not been confirmed against a real account.

## DeepSeek (`DeepSeekProvider`, experimental)

**Key.** Read from the macOS keychain under the account’s `keychainService` setting (default `Cupo DeepSeek API key`). A missing key → `.notInstalled("DeepSeek needs an API key. Save one in the keychain to use this agent.")`.

**Request**: `GET https://api.deepseek.com/user/balance`, with `Authorization: Bearer <key>`.

**Status overrides**: 200 → the mapping below. 401 → `.needsAuthentication("DeepSeek rejected this API key. Check the key and try again.")`. 403 → `.unavailable("DeepSeek balance is currently unavailable.")`. 429 → `.rateLimited(retryAfter:)`. 500–599 → `.network("DeepSeek is temporarily unavailable.")`. Any other status → `.invalidResponse("DeepSeek answered with an unexpected status (HTTP <code>).")`. A body without a `balance_infos` array → `.invalidResponse("DeepSeek sent a response Cupo could not read.")`. When `is_available` is exactly `false` → `.unavailable("DeepSeek balance is currently unavailable.")`.

**Windows.** None.

**Facts.** One set per entry of `balance_infos` that has a non-blank `currency`: "Balance" from `total_balance`, "Topped up" from `topped_up_balance` and "Granted, not expired" from `granted_balance`, each formatted in the entry’s currency. A missing figure is left out. When no figure is produced (an empty `balance_infos` array, or entries with no readable figure), one fact "Balance" reads "No balance reported" and the reading is still returned. Amounts may be negative, and are shown as such.

**detect**: found when a key exists in the keychain.

## Moonshot AI (`MoonshotProvider`, experimental)

**Status**: experimental. The endpoint and the mapping may change until confirmed against a real account.

**Credentials**: the macOS keychain generic-password item of service `keychainService` (default `Cupo Moonshot API key`), account `nil`, read with `KeychainAccess`. The secret is the API key as plain text. A missing or empty key → `.notInstalled("Moonshot is not set up. Add a Moonshot API key to the macOS keychain.")`. A keychain item that exists but cannot be read → `.needsAuthentication("The keychain item could not be read. Unlock your keychain and try again.")` (thrown by the keychain).

**Request**: `GET https://api.moonshot.ai/v1/users/me/balance` with `Authorization: Bearer <key>`, `Accept: application/json` and the Cupo user agent.

**Status overrides**: 200 → the mapping below. 401 → `.needsAuthentication("Moonshot rejected the API key. Check the key in the macOS keychain.")`. 403 → `.unavailable("Moonshot balance is not available for this account.")`. 429 → `.rateLimited(retryAfter: response.retryAfter)`. 500–599 → `.network("Moonshot is temporarily unavailable.")`. Any other status → `.invalidResponse("Moonshot answered with an unexpected status (HTTP <code>).")`.

**Response** (`fixtures/moonshot/balance.json`): a JSON object whose `data` object contains `available_balance`, `voucher_balance` and `cash_balance` as numbers (or decimal strings accepted by `JSONValue`). Unknown fields are ignored.

- `data` missing or not an object → `.invalidResponse("Moonshot sent a response Cupo could not read.")`.
- A balance field that is missing or not a number is left out. When no balance field can be read, the response is `.invalidResponse("Moonshot sent a response Cupo could not read.")`.

**Mapping**: one fact per balance that is present, in this order: `Available balance`, `Voucher balance`, `Cash balance`. Each value is the amount formatted with two decimals. When `available_balance` is present and not greater than zero, the reading also has one window: id `balance`, kind `.custom`, title `Balance`, `usedFraction` 1, no reset time, no duration, and the note "The available balance is not positive." When `available_balance` is greater than zero, no window is produced. `source: .liveAPI`. `planName` and `accountLabel` are `nil`.

**Window note** (shown with the data-source note on the agent’s detail): Moonshot AI reports an account balance, not a time window. Cupo shows the available, voucher and cash balances and flags attention when the available balance is not positive.

**detect**: found when the default keychain service `Cupo Moonshot API key` holds a generic-password item. The check asks whether the item exists and does not read its secret. Found → `A Moonshot API key was found in the macOS keychain.`; otherwise `Moonshot is not set up. Add a Moonshot API key to the macOS keychain.`

---

## SiliconFlow (`SiliconFlowProvider`, experimental)

**Status**: experimental. The endpoint and the mapping may change until confirmed against a real account.

**Credentials**: the macOS keychain generic-password item of service `keychainService` (default `Cupo SiliconFlow API key`), account `nil`, read with `KeychainAccess`. The secret is the API key as plain text. A missing or empty key → `.notInstalled("SiliconFlow is not set up. Add a SiliconFlow API key to the macOS keychain.")`. A keychain item that exists but cannot be read → `.needsAuthentication("The keychain item could not be read. Unlock your keychain and try again.")` (thrown by the keychain).

**Request**: `GET https://api.siliconflow.com/v1/user/info` with `Authorization: Bearer <key>`, `Accept: application/json` and the Cupo user agent.

**Status overrides**: 200 → the mapping below. 401 → `.needsAuthentication("SiliconFlow rejected the API key. Check the key in the macOS keychain.")`. 403 → `.unavailable("SiliconFlow account information is not available for this account.")`. 429 → `.rateLimited(retryAfter: response.retryAfter)`. 500–599 → `.network("SiliconFlow is temporarily unavailable.")`. Any other status → `.invalidResponse("SiliconFlow answered with an unexpected status (HTTP <code>).")`.

**Response** (`fixtures/siliconFlow/user-info.json`): a JSON object whose `data` object contains `balance`, `chargeBalance`, `totalBalance` as numbers (or decimal strings accepted by `JSONValue`) and `status` as a string. Unknown fields are ignored.

- `data` missing or not an object → `.invalidResponse("SiliconFlow sent a response Cupo could not read.")`.
- A field that is missing or not of the expected type is left out. When no balance field and no status can be read, the response is `.invalidResponse("SiliconFlow sent a response Cupo could not read.")`.

**Mapping**: one fact per field that is present, in this order: `Balance`, `Charge balance`, `Total balance`, `Status`. Balance values are formatted with two decimals; status is the string as sent. When `status`, trimmed and compared case-insensitively, is not `normal`, the reading also has one window: id `account_status`, kind `.custom`, title `Account status`, `usedFraction` 1, no reset time, no duration, and the note "The account status is not normal." When `status` is `normal`, no window is produced. `source: .liveAPI`. `planName` and `accountLabel` are `nil`.

**Window note** (shown with the data-source note on the agent’s detail): SiliconFlow reports an account balance and status, not a time window. Cupo shows the balance, charge balance, total balance and status, and flags attention when the status is not normal.

**detect**: found when the default keychain service `Cupo SiliconFlow API key` holds a generic-password item. The check asks whether the item exists and does not read its secret. Found → `A SiliconFlow API key was found in the macOS keychain.`; otherwise `SiliconFlow is not set up. Add a SiliconFlow API key to the macOS keychain.`

---

## Declarative API-key providers (schema 1)

These providers are read from embedded schema-1 definitions in `providers/definitions/` through one production `DeclarativeProvider`. Each shipped definition is exposed as its own `ProviderKind` and appears in the catalog as **Experimental**. A declarative provider is discovered only when its default macOS keychain generic-password service holds an item; detection asks whether the item exists and does not read the secret.

**Credentials.** The secret is the API key as plain text in the macOS keychain generic-password item of service `keychainService` (default per provider, below), account `nil`. The key is read only through `ProviderEnvironment.keychain`, never logged, and never persisted by Cupo. A missing or empty key → `.notInstalled("Add an API key to the macOS keychain service \"<service>\" to use this agent.")`.

**Requests.** Each definition names its HTTPS request(s), headers and body. Requests run through `environment.http` with the normal Cupo user agent. Redirects are refused. A definition that names a setting uses the account setting value; xAI prepaid credit requires `teamID`.

**Status mapping.** 200 with an accepted status → parse and map the response. 401 or 403 → `.needsAuthentication("Check the API key.")`. 429 → `.rateLimited(retryAfter: response.retryAfter(relativeTo: now))`. 500–599 → `.network("The provider could not be reached.")`. Any other status → `.unavailable("The provider has no usage available for this account.")`. A body that cannot be parsed, or that is missing a value the definition names, → `.invalidResponse(<reason>)`.

**Shipped providers.** These are the schema-1 definitions whose Swift evaluator already passes the checked-in conformance cases:

| Provider | Definition | Default keychain service | Request | What Cupo shows |
| --- | --- | --- | --- | --- |
| Synthetic | `synthetic` | `Cupo Synthetic API key` | `GET https://api.synthetic.new/v2/quotas` with `Authorization: Bearer <key>` | Subscription quota window (used/limit) and renewal time fact. |
| DeepInfra balance | `deepinfra` | `Cupo DeepInfra API key` | `GET https://api.deepinfra.com/payment/checklist` with `Authorization: Bearer <key>` | Balance facts (total, topped up, granted). |
| StepFun | `stepfun` | `Cupo StepFun API key` | `GET https://api.stepfun.com/v1/accounts` with `Authorization: Bearer <key>` | Account balance facts. |
| Resemble AI | `resemble-ai` | `Cupo Resemble AI API key` | `GET https://app.resemble.ai/billing/api/v1/wallet` with `Authorization: Bearer <key>` | Wallet facts (balance, auto top-up). |
| Vercel AI Gateway | `vercel-ai-gateway` | `Cupo Vercel AI Gateway API key` | `GET https://api.vercel.com/v1/credits` with `Authorization: Bearer <key>` | Credit balance facts in USD. |
| Z.AI GLM Coding Plan | `zai` | `Cupo Z.AI API key` | `GET https://api.z.ai/api/monitor/usage/quota/limit` with raw `Authorization: <key>` | 5-hour token-usage window from `TOKENS_LIMIT`. |
| Hyperbolic credit balance | `hyperbolic` | `Cupo Hyperbolic API key` | `GET https://api.hyperbolic.ai/v2/customer/balance` with `Authorization: Bearer <key>` | Credit balance facts in USD. |
| xAI prepaid credit | `xai-prepaid-balance` | `Cupo xAI management API key` | `GET https://management-api.x.ai/v1/billing/teams/<teamID>/prepaid/balance` with `Authorization: Bearer <key>` | Prepaid credit left fact in USD; requires `teamID` setting. |
| Novita AI balance | `novita` | `Cupo Novita AI API key` | `GET https://api.novita.ai/openapi/v1/billing/balance/detail` with `Authorization: Bearer <key>` | Balance facts in USD. |

`source: .liveAPI`. `planName` and `accountLabel` are `nil` unless a definition names a plan source.

---

## Custom agent and `cupo-probe`

### Hand-maintained windows (`ManualProvider`, and the Gemini app)

A pure computation from `account.manualWindows`, with no input or output, shared by the custom agent and the Gemini app. For each window with period `p = periodSeconds` (at least 60 seconds):

- The next reset is `anchor + k·p` for the smallest integer `k` (possibly negative) that makes it strictly later than `now`.
- The current period starts at `next reset − p`.
- A window that follows the calendar month (`followsCalendarMonth`) resets on the day and at the time of its anchor, read in UTC, in every calendar month. In a month too short for that day, it resets on the month’s last day. Its duration is the length of its current period, 28 to 31 days. Any other window resets every `periodSeconds` from its anchor.
- A window whose `scheduleIsPlaceholder` is `true` has no reset time (`resetsAt` is `nil`), whatever its reading. Its duration is still the length of its current period. The schedule becomes real when the user saves a reset time, in the editor or in Update Usage, or saves a percentage.
- The window has a **current** reading when its usage was entered at or after the start of the current period: `usedFraction = usedPercent / 100`. It is **missing** when no usage has been entered yet: `usedFraction` is 0 and the note is "Not entered yet". It is **outdated** when the last entry belongs to an earlier period: `usedFraction` is 0 and the note is "Not updated since the last reset". A missing or outdated window keeps its reset time, `resetsAt` = the next reset, and its duration.
- An anchor that is not a finite date has no schedule: its reset is unknown, and no entry can be placed in a period, so the window is `missing` or `outdated`, never current.
- `id = "manual:<window uuid>"`, with `kind` and `duration = p`. An empty title becomes `Window`.

No windows → `.unavailable("Add at least one window to this agent.")`. `source: .manual`, and `dataAsOf` is the time of the latest entry. `ManualProvider.detect` → `.notFound("Custom agents are added by hand.")`.

A new hand-maintained agent starts with two windows, "5-hour window" and "Weekly", both missing, with their first reset one period from its creation.

### `cupo-probe`

`Sources/cupo-probe/main.swift` is a diagnostic tool that the maintainers run to check the providers against the real machine, and to count the tokens in the session logs. Its logic is in `Sources/CupoProviders/Diagnostics/`.

```
cupo-probe [--json] [--show-account] [<provider kind>]
cupo-probe --tokens [--json] [<provider kind>]
cupo-probe --scan [--json]
```

**Checking providers** (the default):

- With no kinds, every registered provider except the hand-maintained one (`manual`) is checked, one after another. A hand-maintained kind is checked when it is named.
- For each provider it runs `detect` and then `fetchUsage` for a default account (`AccountFactory.makeAccount(kind:existing:now:)`), in `ProviderEnvironment.live()`.
- It prints one block per provider: `<name> (<kind>)`, the detection line (`Detected: yes.` or `no.` and the summary), the account label when asked (`Account:`), then either `Error:` with the case name and `Message:` with the sentence, or the plan, the source, `Data as of:` when the reading has one, one line per window and the facts (`Facts: none` when there are none).
- A window line reads the title (with its group in brackets), then `used` and `left` percentages when the window has a current reading or `reading <state>` when it has not, then `resets <ISO 8601 UTC> (<countdown>)` or `reset unknown`, the token figures when the reading has them (`tokens used`, and `<n> tokens left` with `(exact)` for a budget or `≈ <n> tokens left` for an estimate), and the note.
- `--json` prints one JSON array with one object per provider, with the keys `kind`, `name`, `detected`, `detection`, `error` (`{case, message}` or `null`), `plan`, `source`, `dataAsOf`, `windows` and `facts` (`{label, value}`), and `accountLabel` only with `--show-account`. Each window object has the keys `id`, `kind`, `title`, `group`, `usedFraction`, `remainingFraction` (`null` without a current reading), `resetsAt`, `duration`, `isDisabled`, `reading`, `tokensUsed`, `estimatedTokensLeft`, `tokensLeftIsExact` and `note`. Absent values are `null`.

**Counting tokens** (`--tokens`):

- With no kinds, it counts the logs of every kind that has a token reader: `claudeCode` and `codex`. A kind without a reader is reported as having no readable logs.
- For each kind it counts the tokens of the last 5 hours, the last 24 hours and the last 7 days, with a token ledger over an in-memory storage: the probe never writes to Cupo’s data folder. Each call reads a bounded amount of log data, so a large backlog takes several calls, and each call prints one progress line to standard error (`<name>: call <n> is complete.`, `<name>: left a backlog; counting again.`, or `<name>: found no readable log files.`). The count stops after 60 calls.
- The status of each kind is `complete`, `noReadableLogs` (no log can be read) or `incomplete` (the logs still hold unread data after 60 calls). An incomplete count prints `The count did not finish: the logs still hold unread data after 60 calls. No figures are shown.` and no figures.
- The text report prints, per kind, `<name> (<kind>)`, `Log files considered: <n>`, `Calls: <n>, time: <seconds> s`, and then for a complete count, per interval (`Last 5 hours`, `Last 24 hours`, `Last 7 days`), five rows: `Input`, `Output`, `Cache read`, `Cache write` and `Total`, each as the exact count and in the app’s form, such as `Total: 1200 (1.2k)`. A count without readable logs prints `No readable log files.`.
- The JSON report is one array with one object per kind, with the keys `kind`, `name`, `status` (`complete`, `noReadableLogs` or `incomplete`), `logFiles`, `calls`, `seconds` and `intervals`. `intervals` is empty unless the count completed; each entry has `interval` (`last5Hours`, `last24Hours` or `last7Days`), `input`, `output`, `cacheRead`, `cacheWrite` and `total`.
- The report never prints a file path, a session identifier or any text from a log. `--show-account` does not apply to `--tokens`.

**Listing the agents** (`--scan`). It prints each agent kind that the app reads, with its detection sentence (`Detected: yes.` or `Detected: no.`), and the templates tracked by hand that are found on this Mac, each with the sentence that says what was found. Only the templates that are found are listed, in the text and in the JSON. It checks no usage and adds no agent. `--json` prints one object with the arrays `readAutomatically` and `trackedByHand`.

**Usage and exit status.** `-h` or `--help` prints the usage and exits with 0, and so does a report, including when a provider reports an error. An unknown option, an unknown kind, a kind without token logs for `--tokens`, or `--show-account` with `--tokens` prints the usage to standard error and exits with 2, and nothing is checked.

The probe never prints a token, because it handles only `ProviderReading` values, `ProviderError` messages and token counts.

---

## Token counts

Some agents keep session logs on this Mac that record how many tokens each request processed. Cupo reads them for two agents, Claude Code and Codex, to show the tokens of each usage window beside its percentage. Counting is local and read-only, and only the token numbers, the timestamps and a request identifier leave a log line. The text of a conversation is never kept, returned or logged.

**Claude Code** (`ClaudeCodeTokenLog`). The `*.jsonl` logs under `~/.claude/projects` are searched up to six folder levels deep, and only those modified at or after the start of the earliest interval are read. Only an `assistant` line that carries `usage` is a sample:

- `usage.input_tokens` → input; `usage.output_tokens` → output; `usage.cache_read_input_tokens` → cache read; `usage.cache_creation_input_tokens` → cache write. A missing count is zero, and a count that is negative, fractional or above 10¹² is zero.
- The sample’s identifier is `message.id`.

Claude Code writes one line for each content block of an assistant message, and every line of a message has the same `message.id`. The first line carries the usage as it stood when the message started, which is a handful of output tokens, and the last line carries the final usage. For each message identifier the ledger keeps the largest tally it has read. A later line that raises a count adds only the excess, to the minute of the message’s first line, so the total does not depend on where a read stopped, and a later line with smaller counts changes nothing. A sample without an identifier is counted as it comes. The identifiers of the most recent 512 samples of each file are remembered, so a message that one read splits is counted once. A message whose identifier has been forgotten is counted again, which is a known limit of the bounded memory.

**Codex** (`CodexTokenLog`). The `rollout-*.jsonl` logs under the `sessions` and `archived_sessions` folders of the account’s Codex home are searched up to four folder levels deep. Only a `token_count` event that carries `payload.info.last_token_usage` is a sample:

- Codex reports cached input inside the input count. The sample’s input is therefore the input count less the cached input, and the cached input is the cache read. The output count already includes the reasoning tokens.
- `cache_write_input_tokens` → cache write.
- The sample’s identifier is the running total of the event, `info.total_token_usage.total_tokens`. A repeated event carries the same running total, so it is counted once.

**Tokens of a window** (`AppModel+Tokens`). A window that counts (not disabled, with a current reading, and a known start that is not after now) is counted over `[start, now]`, where the start is the reset time less the window’s length. Its `tokensUsed` is the fresh count: input, output and cache writes. Cache reads are not in it, because they re-count context that the window did not process anew. They are kept in `tokenBreakdown`, with the other three counts, and the estimate of the tokens left extrapolates from the fresh count. A refresh waits at most 20 seconds for the count. When the count is not ready in that time, the reading is shown without token figures and the count goes on in the ledger. When a backlog remains, the app starts one background catch-up count for the account. It yields between its calls, makes at most 200 calls, and writes the figures into the snapshot when its windows are still current. No provider is asked for this. Demo mode counts nothing, and neither do agents without a token reader.

**The ledger** (`TokenLedger`, an actor). It keeps, for each log file, how far the file has been read (the byte offset, the size and the modification time), and the tokens of each minute. A call reads only the bytes that arrived since the previous call, so a log is read once however often it is counted. Limits of one call: 256 MiB of new bytes, read in chunks of 1 MiB; a line of more than 8 MiB is skipped. A file that is smaller, or older, than when it was last read has been replaced, and it is read again. When the ledger is saved, files that have not been listed for 35 days are dropped, and so are the minutes older than that. The ledger is saved as `token-ledger.json` in the data folder. Its document carries a version: a document of another version, or one that cannot be decoded, is discarded and the logs are counted again. A saved document that cannot be read is not overwritten in that run.

The ledger is saved at most every ten minutes while it changes, when a backlog completes, and when the app quits. Quitting waits at most two seconds for the save. A ledger that is lost only means that its logs are read again at the next launch.

**The tokens left.** `TokenEstimate.tokensLeft` extrapolates from the tokens used: `tokensUsed × (1 − usedFraction) ÷ usedFraction`, rounded. It is given only when tokens were counted and the window is between 5% and 99.5% used; below 5% there is too little usage to extrapolate from, and from 99.5% on the estimate would be a rounding artefact. The result is always an estimate, shown with "≈". The remainder of a token budget that the user sets is exact (`tokensLeftIsExact`), and it is shown without "≈".

**Limits.** The counts cover only the sessions recorded on this Mac, in the folders above. A session run on another Mac, or in a tool that writes no local log, is not counted. The tokens of a window are counted from its start, not from the moment the Mac was first used.

---

## How Cupo runs other tools

Cupo starts the command-line tools of the agents it reads: `agy`, `claude`, `codex`, `gh`, `grok`, and the system tools `/usr/bin/security` (the keychain) and `/usr/bin/sqlite3` (OpenCode’s database). For a Codex profile in another folder it starts `/usr/bin/env` as well. macOS holds the app that starts a tool responsible for everything the tool touches. A tool that tidies its own files in the user’s folders would therefore make macOS ask the user for access on Cupo’s behalf. Each child process is confined so that this cannot happen.

**The profile.** Every command runs as `/usr/bin/sandbox-exec -p <profile> <executable> <arguments>`. The profile allows everything, then denies, for each protected folder that is left, the reading of its data and every change inside it:

```
(version 1)(allow default)(deny file-read-data (subpath "<folder>") (with no-report))(deny file-write* (subpath "<folder>") (with no-report))
```

A backslash and a double quote in a folder’s path are escaped. Reading the data is denied, but the metadata of the folder stays readable, so that a tool’s "does this folder still exist?" check answers yes and the tool never prunes its own records. A refused access fails with the system error "Operation not permitted"; the maintainer verified on the owner’s Mac that it shows no dialog.

**The protected folders** are, under the home folder: `Desktop`, `Documents`, `Downloads`, `Movies`, `Music`, `Pictures`, `Library/Mobile Documents` and `Library/CloudStorage`. Each one is listed in its literal spelling and, when a symbolic link makes it differ, in its physical spelling, so both are protected. A folder that does not exist yet is listed too.

**The exemptions.** A protected folder is left out of the profile when a path that the command needs is that folder or lies inside it. The paths a command needs, in their physical spelling, are:

1. the executable of the command;
2. every argument that is an absolute path, and the value of every `NAME=/absolute/path` argument (this is how the Codex bridge passes `CODEX_HOME`, and how a database or a configured executable path reaches a tool);
3. the destination of every symbolic link that is a direct child of the home folder, hidden links included. A user who keeps `~/.codex` in `~/Documents/dotfiles` keeps a working Codex agent.

An exemption applies to the whole protected folder, not only to the path that needs it: while such a folder is left out, every tool may reach it. A symbolic link that is itself a protected folder, or lies inside one, exempts nothing. For example, when `~/Downloads` is a link to a folder on another disk, the link’s destination does not unprotect the Downloads folder, and both of its spellings stay in the profile. Containment compares whole path components, never string prefixes, and ignores the case of names: `/Users/a/Documents2` is not inside `/Users/a/Documents`.

**Fallbacks.** When the sandbox launcher is missing or is not an executable file, the command runs unconfined, and Cupo logs that once in the `process` category, without the profile, a path or an argument. When the executable is not an executable file, or no protected folder is left, the command is returned unchanged: a missing tool still fails to start as it did before.

**The working directory and environment.** Every child starts in the directory `/`, whatever folder Cupo was started from. Its environment is an allow-list: `HOME`, `USER`, `LOGNAME`, `SHELL`, `TMPDIR`, `LANG`, `LC_ALL` and `PATH`, each only when set in the app’s own environment. All other variables are dropped, including `CODEX_HOME`, `OLDPWD`, `BASH_ENV`, `NODE_OPTIONS` and `DYLD_INSERT_LIBRARIES`. It also has `PWD=/`, `NO_COLOR=1` and `TERM=dumb`, and a `PATH` made of the tool folders listed in `ARCHITECTURE.md` followed by the app’s own `PATH`.

**Timeouts.** A tool that does not finish within its limit is terminated with its whole process group: a termination signal first, and a kill after two seconds to any member still running. Errors name the original tool, never the launcher.

