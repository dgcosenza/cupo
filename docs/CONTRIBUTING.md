# Contributing

This guide applies to every change to Cupo. Read it completely before you change any code. The reference documents describe the rest:

| Document | What it covers |
| --- | --- |
| `docs/ARCHITECTURE.md` | Targets, the shared contract, each component and its rules |
| `docs/PROVIDERS.md` | The exact request, response, mapping and message of each provider, the token counts and the confinement of the tools Cupo starts |
| `docs/DESIGN.md` | The visual and interaction specification of the interface, including motion |
| `docs/PROVIDERS-CONTRIBUTING.md`, `providers/SCHEMA.md` | How to add a provider definition, and the format it must follow |
| `docs/fixtures/` | Sanitized provider responses, the source of the test fixtures |
| `Sources/CupoCore/Contract/` | The shared types and protocols. Read all of it before you change anything else. |

Cupo is a native macOS app, built as a Swift package. There is no Xcode project.

## 1. Toolchain

The development machine has the Swift Command Line Tools and no Xcode. That rules out several things that are normally available:

- **Build with `Scripts/build.sh` and test with `Scripts/test.sh`.** Never call `swift build` or `swift test` directly: the wrappers select the macOS 26 SDK and pass the Swift Testing plugin path, without which nothing compiles. `Scripts/test.sh --filter <Name>` runs a subset. `Scripts/build.sh release` builds the release binaries.
- **Do not use** `xcodebuild`, `#Preview`, `@Previewable`, `@Entry`, SwiftData (`@Model`, `@Query`), `Bundle.module`, asset catalogs (`.xcassets`), string catalogs (`.xcstrings`), Interface Builder files or XCTest. Their compiler plugins and build tools are not installed.
- **Tests use Swift Testing**: `import Testing`, `@Suite struct <Name>`, `@Test func <name>()`, `#expect(<expr>)`, `#require(<expr>)`. A test file imports `@testable import CupoCore` and the other target under test. Fixtures are embedded as Swift raw string literals (`#"""` and `"""#`) copied from `docs/fixtures/`.
- **Swift Testing rejects `try` and `await` inside `#expect(<expr>)` and `#require(<expr>)`.** Evaluate the expression into a local first, then assert on the local, or use `#expect(throws: SomeError.self) { try f() }`.
- **The deployment target is macOS 26** and the language mode is Swift 5. `@Observable`, `@State`, `@Binding`, `@Environment`, `@Bindable` and `@AppStorage` are available.
- **Check that an API exists before you rely on it.** The SDK interfaces are plain text. Run `source Scripts/env.sh` to get `$SDKROOT`, then search the interface, for example `grep -n "func glassEffect" "$SDKROOT/System/Library/Frameworks/SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/arm64e-apple-macos.swiftinterface"`. SwiftUI’s API is split between `SwiftUI.framework` and `SwiftUICore.framework`.
- **A build takes one to three minutes.** Do not run two builds at once. Keep `CUPO_JOBS` at its default of 2 on a machine with 8 GB of memory.
- A linker warning about a missing search path in `<path>/CommandLineTools/Developer/Library/Frameworks` appears on every build. It is harmless.
- **Never use `pkill`, `killall` or any other broad kill** on `Cupo`, `swift-build`, `swift-test` or similar. Other programs on the same machine may be running them. Stop only a process whose PID you started yourself. `Scripts/dev/snapshot.sh` and `Scripts/dev/selftest.sh` start and stop their own app instance.

## 2. Engineering rules

### Secrets

Cupo handles other tools’ sign-in tokens. A mistake here signs the user out of their tools or leaks their accounts.

1. A token lives in a local variable for the duration of one request and nowhere else. Never store one in a property, a cache, `UserDefaults`, a file, a log line, an error message, a `ProviderReading`, a `UsageFact` or a test fixture. Fixtures use the obviously fake values in `docs/fixtures/`.
2. Never write to, move or delete a file or keychain item that belongs to another tool: `~/.codex`, `~/.claude`, `~/.grok`, `~/.gemini`, `~/Library/Application Support/Grok Bot`, OpenCode’s database and key files, or the keychain. Read only.
3. Never call an OAuth token endpoint of Anthropic, OpenAI or xAI. Their refresh tokens rotate, so a refresh from Cupo would sign the user out of the real tool. When such a session has expired, the provider asks the official CLI to renew it, as `docs/PROVIDERS.md` specifies, or throws `ProviderError.needsAuthentication`. The one exception is the Gemini CLI access token, which is renewed in memory and never written anywhere.
4. Send requests only to the hosts listed for your provider in `docs/PROVIDERS.md`. Never call an inference, onboarding or account-changing endpoint.
5. Error messages are written in plain English. Never interpolate a response body, a header, a URL with a query string or a token into an error. A status code and a short description are enough.
6. Do not run live network probes, and do not read the user’s real credentials, while developing. Unit tests with the fakes are the verification. A script, a scheduled job or an agent never starts `cupo-probe`, and never starts the app outside demo mode: both read the real sign-ins of the Mac, and a second reader can renew a rotating sign-in that the user’s own tool holds. For a provider definition, the manual check in `docs/PROVIDERS-CONTRIBUTING.md`, section 6, is the one step that calls a live endpoint.

### Robustness

- Provider responses change without notice. Parse them with the tolerant `JSONValue` helper, never with a rigid `Codable` struct that fails on an unknown or missing field. A missing optional field degrades the reading; it does not fail it.
- Never force-unwrap or force-try anything derived from external data. A constant URL literal is the only acceptable force unwrap.
- Every failure a provider can hit maps to exactly one `ProviderError` case, as `docs/PROVIDERS.md` lists. `fetchUsage` throws nothing else except `CancellationError`.
- Every percentage is converted to a fraction and clamped to `[0, 1]`. `QuotaWindow` does the clamping.
- Dates are parsed with `FlexibleDateParser`. Providers send ISO 8601 text with and without fractional seconds, with `Z` or a numeric offset, and Unix seconds or milliseconds.

### Concurrency

- UI types and `AppModel` are `@MainActor`. Providers are stateless `Sendable` structs. Shared mutable state lives in an `actor` or behind a lock.
- Do not call `DispatchSemaphore.wait()` or another blocking call inside `async` code.
- Do not use `@unchecked Sendable` or `nonisolated(unsafe)` to silence a diagnostic, except on a class whose state is fully protected by a lock that you wrote.

### Style

- Everything in the repository is English: identifiers, comments, documentation and user-facing strings. The app ships in English only, and its strings stay localizable (see `docs/ARCHITECTURE.md`, "User-facing strings").
- Every public type and function has a one-line `///` comment that states its behaviour, not its implementation.
- Comments explain why something non-obvious is done. They do not narrate the code.
- Use `os.Logger(subsystem: "net.fnxlabs.cupo", category: <category>)`, never `print`, in library targets. The categories are `persistence`, `notifications`, `process` and `token-ledger`. Never pass a logger dynamic data that could contain a secret, a profile, a path under the home folder or a line of a log.
- Keep files under roughly 400 lines. Split a file by responsibility.
- Add no package dependencies. Use only Apple frameworks.
- Leave no unfinished-work markers, placeholder implementation, commented-out code or unused declaration behind.
- The shared contract in `Sources/CupoCore/Contract/` changes additively. A change that renames or removes a public declaration affects every target and needs a review of all of them.

### Tests

- Every change to behaviour ships with tests in the test target that matches the code: `CupoCoreTests`, `CupoProvidersTests` or `CupoUITests`.
- Test the behaviour the specification promises, including the failure paths: a missing file, malformed JSON, HTTP 401, 403, 429 and 500, an expired session, a value out of range and a reset time in the past.
- Tests never touch the network, the real home directory, the real keychain or the system clock. Inject a `ProviderEnvironment` built from the fakes in `CupoTestSupport`, with a fixed `now`.
- Tests that start real processes may run only tools under `/bin` and `/usr/bin` (for example `/bin/cat`, `/bin/sh`, `/usr/bin/sqlite3` on a database that the test creates, or `/usr/bin/sandbox-exec` in the confinement tests). They work only on files in a temporary folder that the test creates and removes. A test of a provider’s own CLI uses the fake process runner.
- No test asserts on elapsed wall-clock time, neither an upper nor a lower bound. A test waits for the condition itself, with the bounded-wait helpers, and asserts the outcome.
- A test that only asserts that the code does not crash is not a test.
- Do not delete or weaken a test to make a run pass. If a test fails and you cannot fix the cause, report the failure with its output.

## 3. Scripts

| Script | Purpose |
| --- | --- |
| `Scripts/build.sh [debug\|release]` | Builds the package with the toolchain settings of `Scripts/env.sh`. |
| `Scripts/test.sh [--filter <Name>]` | Runs the test suite. |
| `Scripts/lint.sh` | Checks the sources and the tracked files: no `try!`, `fatalError(`, `print(` or `http://` in `Sources/` outside `cupo-probe`, no trailing whitespace, a final newline in every text file, and no tabs in YAML. Used by CI. |
| `Scripts/ci-local.sh` | Runs lint, `Scripts/build.sh` and `Scripts/test.sh` in the CI order, for a pre-push check. |
| `Scripts/bundle.sh [--open]` | Builds the release binaries and assembles `build/Cupo.app`, with `build/cupo-probe` beside it. |
| `Scripts/check-bundle.sh <Cupo.app>` | Verifies a bundle: the executable, the property list, the identifier, the icon, the `en.lproj` folder and the code signature. |
| `Scripts/install.sh [--no-launch] [--skip-build]` | Installs the bundle. It quits only the copy it replaces. |
| `Scripts/make-icon.swift` | Draws `Resources/AppIcon.icns`. Run it as `source Scripts/env.sh && swift Scripts/make-icon.swift Resources/AppIcon.icns`. |
| `Scripts/dev/snapshot.sh` | Renders the windows of the debug build to PNG files for visual checks, in background mode. |
| `Scripts/dev/selftest.sh` | Runs the interface self-test of the debug build and reports the result. It takes the keyboard focus. |

To test the installer, set `CUPO_INSTALL_DIR` to a temporary folder and pass `--no-launch`. Without that variable the script installs into `/Applications`, which replaces the copy the user runs.

CI runs `Scripts/lint.sh`, `Scripts/build.sh` and `Scripts/test.sh` on a macOS 26 runner. `Scripts/ci-local.sh` runs the same three steps locally, in the same order. The workflows in `.github/workflows/` are configured but have not run on GitHub yet, so a local run is the only check available until the first push.

## 4. Visual verification and the self-test

A view that compiles can still look wrong. After a change to the interface, build it and look at it:

```bash
Scripts/dev/snapshot.sh "$TMPDIR/cupo-shots/overview" --demo --show overview
Scripts/dev/snapshot.sh "$TMPDIR/cupo-shots/overview-light" --demo --show overview --appearance light
Scripts/dev/snapshot.sh "$TMPDIR/cupo-shots/detail" --demo --show agent:claudeCode
```

The script launches the debug build with the arguments you pass, waits `CUPO_SNAPSHOT_DELAY` seconds (five by default), writes one PNG per window (`<prefix>-1.png`, `<prefix>-2.png` and so on; a sheet is its own window) and quits the app it started. Open the PNG files with an image viewer and inspect them in both appearances and at a narrow window size (`--window-size 800x560`). Look for clipped or truncated text, overlapping elements, misaligned baselines, uneven spacing, unreadable contrast, empty areas and layouts that break with long names. Fix the view and shoot again until the result matches `docs/DESIGN.md`. The launch arguments are listed in `docs/ARCHITECTURE.md`, section 10.

- **Background mode.** A snapshot runs the app with `--background`: the app never activates itself, and each of its windows is ordered behind the windows of other applications instead of being brought forward. The person at the Mac keeps the keyboard focus, and the capture is the same as a foreground one, because a window behind other windows stays on screen. Set `CUPO_SNAPSHOT_FOREGROUND=1` to run the app in the foreground instead.
- Always pass `--demo`. Demo mode shows synthetic data and never touches a real account. The script refuses to run without `--demo` unless `CUPO_SNAPSHOT_ALLOW_LIVE=1` is set, which only a maintainer should do.
- Keep snapshot folders outside `Sources`, for example under `$TMPDIR`.
- For a settled frame of an animated view, pass `--motion off`, which shows every view in its final state at once. The motion section of the component gallery (`--show gallery:motion`) shows each button style and symbol role.
- If the app exits before the snapshot, the script prints its last error lines. A crash at launch is a defect that must be fixed before the change is finished.

The interface self-test is a debug-build check that drives the app’s own windows and controls. `Scripts/dev/selftest.sh` runs `--demo --ui-selftest` and does the following:

- It runs ten steps and reports each as `passed`, `failed` or `inconclusive`. A step is inconclusive when another application took the focus while it ran, or when its starting condition could not be met after its retries. An inconclusive step says nothing about the app.
- It prints one summary line, lists the failed and the inconclusive steps, and writes the JSON report: an array of `{step, status, detail}`. The report defaults to `$TMPDIR/cupo-selftest/report.json`.
- Exit status: 0 when every step passed; 1 when a step failed, when no step ran, or when the run did not finish within 120 seconds; 3 when no step failed but some were inconclusive; 2 for a wrong command line.
- **It takes the keyboard focus for the whole run.** Run it only when nobody is using the Mac. The snapshot script and the self-test share one lock, so the two never overlap.

## 5. Definition of done

A change is finished when all of these are true:

1. `Scripts/build.sh` ends with `Build complete!`, and the files you changed produce no warnings.
2. `Scripts/test.sh` passes. Run the whole suite, not only your own tests.
3. You have re-read every changed file against this guide and against the reference document for its area, and fixed what you found.
4. Your change does not leave unfinished-work markers, a `fatalError` stub that says a feature is missing, commented-out code or a placeholder behind. Search the files you changed for such markers before you finish.
5. A change to the interface has fresh snapshots of every screen it touches, in light and dark appearance, that match `docs/DESIGN.md`.
6. A change to a provider has tests for each row of its failure table, for every setting override and for the exact request, and it matches `docs/PROVIDERS.md`. A change that the user can see, a launch argument, a `cupo-probe` output or a sentence of the interface is reflected in `README.md`, `docs/PROVIDERS.md` or `docs/DESIGN.md`, as it applies.

Report what you verified and what you did not. A change that does not build is not finished, whatever else it does.
