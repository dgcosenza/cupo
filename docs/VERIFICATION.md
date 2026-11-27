# Verification record

This record separates manual real-account checks from fixture-only workspace checks. Automated
jobs never touch real accounts (see `docs/CONTRIBUTING.md`). The provider entries below are manual
checks by a maintainer on their own Mac, with their own sign-ins.

A reader is listed as checked only when its live answer was read and its windows matched what the
vendor reported at that moment. Anything else is described as what it is.

## 13 October 2026 — macOS 27, Apple silicon, build 202610130849

Checked with `cupo-probe` (which runs the app's providers) and with the installed app.

| Agent | Result |
| --- | --- |
| Claude Code | Checked on a Pro plan. The 5-hour and weekly windows matched the raw answer of the usage endpoint, including an unstarted 5-hour window and the "weekly usage by product" fact. The sign-in renewal command was checked on 11 October. |
| Codex | Checked on a Plus plan. Both windows matched the raw answer of the usage endpoint; an unstarted window is reported as not started. The `codex app-server` bridge was checked inside the sandbox profile on 12 October. |
| Antigravity | Checked. Both model groups and their 5-hour and weekly windows matched the output of `agy -p /usage`. |
| Grok Build | Checked on a SuperGrok plan: the weekly window and the product shares. |
| Grok Bot | Checked: the weekly window read from the app's local cache, shown with the cache's age. |
| OpenCode | Checked. The token totals and the models of the week matched a direct read-only query of OpenCode's database; the OpenRouter free allowance and the credit were read with the key OpenCode uses; the rate-limit fact matched a line of OpenCode's log. |
| GitHub Copilot | Checked on a Free plan: chat and completion allowances and the monthly reset. Paid plans, premium requests and unlimited allowances rest on fixtures of the same shape. |
| Gemini CLI | Not checked: the account used has no Gemini CLI plan. Only the "no active plan" answer was observed. |

Also checked on the same days:

- **Token counts.** The Codex count equalled an independent count of the same session logs to the
  token. The Claude Code count equalled an independent count that takes, per message identifier, the
  largest counts; counting the first line of each message instead gave seven times fewer output
  tokens, which is why the ledger takes the maximum.
- **Helper confinement.** A new application identity that only made confined reads of the Downloads
  folder got "Operation not permitted" in about 0.1 s and caused no system dialog; file metadata
  stayed readable. `agy`, `claude`, `grok`, `codex app-server`, `security` and `sqlite3` all worked
  under the profile.
- **Resources.** Installed app with eight agents: about 0.2 % of one core between refreshes, a
  memory footprint of 55–59 MB with a 131–140 MB peak during the first token count, and no leaked
  object from Cupo's own modules (`leaks`).
- **Interface.** The in-app self-test passed all ten steps on the same build.

## 20 October 2026 — macOS 27, Apple silicon, build 202610202308

Automated and interface checks of the source tree and the installed app. No new live-provider
readings were taken; the provider entries above still stand.

- **Tests.** The three Swift Testing suites passed in full: 729 UI tests, 1437 provider tests and
  923 core tests. The suites include the restore, history, token-ledger, permission, termination and
  credential-renewal cases added for the latest fixes.
- **In-app self-test.** `Scripts/dev/selftest.sh` reported 10 passed, 0 failed and 0 inconclusive.
  The steps covered the Overview, Add Agent, detail, rename, Update Usage, duplicate, pause/resume,
  delete with confirmation, the 24-hour and 12-hour clocks, and the menu bar.
- **Installed app.** `/Applications/Cupo.app` was rebuilt and installed, and its build number was
  checked. The Overview, a Claude Code detail, and the General, Notifications and Privacy & Data
  settings tabs were inspected on the installed copy. The three Overview summary tiles were level,
  the detail charts and token figures were drawn, and the demo Notifications tab said that demo
  mode does not send notifications without showing a permission prompt.

## Not yet checked

- The 30 provider definitions in `providers/definitions`: they are written from vendor
  documentation. Offline fixture evaluators cover Synthetic, DeepInfra, StepFun, Resemble AI,
  Vercel AI Gateway, Z.AI, Hyperbolic, xAI prepaid credit and Novita balance in Swift; no product registry reads
  them, and full schema-1 production interpretation and app integration remain open.
- The continuous-integration workflow, which has never run.
