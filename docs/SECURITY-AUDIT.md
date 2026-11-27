# Security audit

This is the record of the security controls in this build, the tests that prove them and the risks that remain. It is a companion to [SECURITY.md](../SECURITY.md), which is the reporting policy. A control is listed only when its code and its test are both in this repository.

## Threat model

**Assets.** The sign-in tokens and API keys of other tools that Cupo reads, the user's agents, settings, usage history and backups, the user's personal folders that helper tools must not reach, and the processes started on the Mac.

**Adversaries and entry points.**

| Entry point | Threat |
| --- | --- |
| A provider's HTTP response | A malformed or hostile body, an error sentence that carries a token, or a redirect to another host. |
| A provider's local file or keychain item | A file that cannot be decoded, or a value that carries a credential into a report. |
| A helper tool and the processes it starts | Reading or changing personal folders, inheriting a secret from Cupo's environment, writing without bound, or surviving a timeout. |
| Cupo's data folder | A file left readable by an older build, a corrupt document, or a second copy claiming the same folder. |
| A user-facing output: the interface, Copy Diagnostics, `cupo-probe`, an export | A credential printed where the user may paste or share it. |
| The network path | A request sent without transport encryption. |

**Trust boundaries.** Provider responses and local files are untrusted input. Child processes are untrusted code. Everything the app prints or copies crosses a boundary to the user and, potentially, to a third party. Cupo's data folder is trusted only after the exclusive lock is claimed.

## Controls and proof

### Transport

- **HTTPS only.** `LiveHTTPClient.send` refuses any URL whose scheme is not `https` before it builds a `URLRequest`, throwing `invalidResponse` with a sentence that names no address. `NetworkMessages` holds the fixed sentences. Source: `Sources/CupoCore/Infrastructure/LiveHTTPClient.swift`. Proof: `LiveHTTPClientTests.nonHTTPSAddressesAreRefusedWithoutNamingTheAddress`.
- **Redirects are refused, not followed.** The session delegate returns `nil` for every redirect, so a 3xx is returned to the caller and an authorization header is never replayed to another host. This policy was not changed by the audit. Source: `RedirectRefusal` in `Sources/CupoCore/Infrastructure/LiveHTTPClient.swift`. Proof: `LiveHTTPClientTests.redirectIsReturnedAsIsAndNotFollowed` and `LiveHTTPClientTests.aCrossHostRedirectIsReturnedAndNeverReceivesTheAuthorizationHeader`.
- **Errors name no address or body.** Transport sentences are constants, and a body over the limit produces a constant sentence. Source: `LiveHTTPClient.swift`, `NetworkMessages`. Proof: `LiveHTTPClientTests.expectTransportFailure` assertions on `!error.message.contains(host)` and `aBodyLargerThanTheLimitIsRefusedWithoutItsContents`.

### Credentials in text leaving the app

- **Strict redaction.** `SecretRedactor` compiles nine patterns once: bearer values, `Authorization:` values, `sk-`/`sk-or-v1-`/`sk-ant-` keys, `ghp_`/`gho_`/`ghu_`/`ghs_`/`github_pat_` tokens, `xai-` keys, `ya29.` tokens, JWTs whose three parts are base64url and whose first part starts with `eyJ`, and the values of seven token query parameters. Ordinary text is untouched and a second pass changes nothing. Source: `Sources/CupoCore/Infrastructure/SecretRedactor.swift`. Proof: `SecretRedactorTests` (seven tests: each pattern, false positives and idempotence).
- **Provider errors.** `ProviderError.message` filters every sentence before it is returned, including sentences built from a response body, and `SnapshotStatus` inherits the filtered text. Source: `Sources/CupoCore/Contract/Snapshots.swift`. Proof: `ProviderErrorRedactionTests`.
- **Copy Diagnostics.** The finished report is filtered before it reaches the pasteboard. Source: `Sources/CupoUI/App/AgentDiagnostics.swift`, called by `AgentActions.copyDiagnostics`. Proof: `AgentDiagnosticsTests.aCredentialInTheNameOrTheStatusIsMasked`.
- **`cupo-probe`.** The text and JSON of the provider, scan and token reports are filtered as finished strings, as is the usage error. Source: `Sources/CupoProviders/Diagnostics/ProbeFormatter.swift`, `ProbeScanFormatter.swift`, `ProbeTokenFormatter.swift` and `ProbeCLI.swift`. Proof: `ProbeFormatterTextTests.credentialsInAReadingOrAnErrorAreMaskedInTheTextReport` and `ProbeFormatterJSONTests.credentialsInAReadingOrAnErrorAreMaskedInTheJSONReport`.

### Local data

- **Owner-only data folder and documents.** The folder and the history folder are created with mode `0700`; documents, the token ledger, quarantine copies and history files are `0600`. Source: `JSONDocumentStore.ensureDirectory`, `appendBytes` and `keepCopy` in `Sources/CupoCore/Persistence/JSONDocumentStore.swift`. Proof: `FileAppStorageLayoutTests.everyDocumentIsOwnerReadableAndReplacingOneKeepsItSo` and `DataFolderModeTests.documentsHistoryAndTheTokenLedgerEndOwnerOnlyInAnOwnerOnlyFolder`.
- **Atomic writes never expose a readable temporary file.** `SecureFileWrite` creates a `0600` temporary file before writing a byte, renames it into place and removes it on failure. Data documents and the two exports use it. Source: `Sources/CupoCore/Infrastructure/SecureFileWrite.swift`, `JSONDocumentStore.writeBytes`, `PrivacySettingsTab.exportBackup`, `PrivacySettingsTab.exportHistory` and `UISelfTest.finish`. Proof: `DataFolderModeTests.theTemporaryFileOfAnAtomicWriteIsOwnerOnlyAndNoTemporaryFileIsLeftBehind`, `replacingAReadableFileMakesItOwnerOnly` and `exportedBackupsAndHistoryCSVsAreOwnerOnly`.
- **One copy holds the folder.** An exclusive advisory lock is claimed at launch and retaken if the folder is recreated; a second copy reads and writes nothing. The lock file is opened with mode `0600`. Source: `FolderLock.swift`, `FileAppStorage.claimDataFolder`. Proof: `EngineSecondCopyConnectionTests`, `FileAppStorageConcurrencyTests`.
- **Unreadable documents are never overwritten.** A file that cannot be decoded is moved aside; a list with bad entries keeps a copy of the original bytes before it is saved over. Source: `JSONDocumentStore.read`, `quarantine` and `keepCopy`. Proof: `FileAppStorageCorruptFileTests`, `FileAppStorageEntryToleranceTests`, `FileAppStorageForeignDataTests`.

### Child processes

- **argv, not a shell.** A child is started with `posix_spawn` from an argument array; shell metacharacters in an argument are printed literally. Source: `ChildProcess.spawn` in `Sources/CupoCore/Infrastructure/ChildProcess.swift`. Proof: `LiveProcessRunnerTests.argumentsArePassedAsAnArrayWithoutAShell`.
- **Environment allow-list.** Only `HOME`, `USER`, `LOGNAME`, `SHELL`, `TMPDIR`, `LANG`, `LC_ALL` and `PATH` are inherited when set, plus `PWD=/`, `NO_COLOR=1` and `TERM=dumb`. Tokens, loader hooks, `CODEX_HOME` and `OLDPWD` never reach a helper. Source: `ChildProcess.childEnvironment`. Proof: `ChildEnvironmentTests.onlyAllowListedVariablesArePassedToChildren`, `anInheritedCodexHomeIsNotPassedOn`, `everyChildSeesRootAsItsWorkingDirectoryAndNoPreviousOne`.
- **Bounded output.** Each stream keeps at most 8 MB and discards the rest, so a chatty child cannot exhaust memory or block on a full pipe. Source: `LiveProcessRunner.outputLimit`, `PipeReader`, `LineSplitter`. Proof: `LiveProcessRunnerTests.outputBeyondEightMegabytesIsDiscardedWithoutBlockingTheChild`, `stderrBeyondEightMegabytesIsDiscardedWithoutBlockingTheChild` and `converseStopsCollectingAtEightMegabytesAndTerminatesTheChild`.
- **A timeout kills the whole process group.** The child leads its own group; a timeout or cancellation sends `SIGTERM`, then `SIGKILL` after two seconds. The child is reaped before the call returns. Source: `ChildProcess.result`, `terminate`, `signalGroup` and `reap`. Proof: `LiveProcessRunnerTests.timeoutTerminatesTheChildAndThrows`, `childThatIgnoresSIGTERMIsKilledAndReaped`, `cancellingTheCallerTerminatesTheChildAndThrowsCancellation` and the `LiveProcessGroupTests` suite.
- **Helper confinement.** Every child runs under `sandbox-exec` with a profile that refuses the protected personal folders, with narrow exemptions for paths the command needs. Source: `HelperConfinement.swift`, `HelperConfinement+Profile.swift`, `HelperPaths.swift`. Proof: `HelperConfinementCommandTests`, `HelperConfinementExemptionTests`, `HelperConfinementProcessTests`, `HelperConfinementProfileTextTests`.

### Shared state

- **Fifteen `@unchecked Sendable` types each document a true invariant** naming the lock, serial queue or immutability that makes concurrent use safe. No new unchecked conformance was added. Source: `Sources/CupoCore`, `Sources/CupoUI` and `Sources/CupoTestSupport`; search for `Invariant:`. Proof by review of the invariant against each implementation; the concurrency behaviour is exercised by `FileAppStorageConcurrencyTests`, `ReadSlotsTests` and the process suites. A comment alone is not compiler-checked.
- **Tokens stay in memory for one request.** Providers read a credential into a local variable, send it to the host their section of `PROVIDERS.md` names and never store, cache or log it. Proof: `ClaudeCodeSecretTests`, `CodexSecretHandlingTests`, `GeminiCLISecretTests`, `GitHubCopilotSecrecyTests`, `GrokBotSecretHandlingTests`, `GrokBuildSecrecyTests`, `OpenCodeSecrecyTests`, `MoonshotSecrecyTests` and `SiliconFlowSecrecyTests`.

## Remaining risks

- **Pattern-based redaction is defence in depth.** A credential with an unknown prefix that is not in an `Authorization:` header or a token query parameter is not matched. Code that builds a message must still never interpolate a response body, URL or token, as `CONTRIBUTING.md` requires.
- **`cupo-probe` reads real sign-ins.** It is a diagnostic for the user, not for scripts or scheduled jobs; running it may renew a rotating session that the user's own tool holds.
- **Other tools' files are read-only but readable as the user.** A process already running as the user can read the same credential files and keychain items. This is explicitly out of scope in `SECURITY.md`.
- **HTTPS relies on the system trust store.** There is no certificate pinning, and a compromised local trust store is not detected here.
- **`sandbox-exec` is deprecated by Apple.** A future macOS could remove it, which would require a different confinement mechanism.
- **Exports go to a user-chosen folder.** The export file is `0600`, but Cupo does not change the permissions of the folder the user picks.
- **`flock` is advisory.** A hostile process can ignore the data-folder lock; it protects two copies of Cupo, not an adversary running as the user.
- **`@unchecked Sendable` is not enforced.** Its correctness depends on the documented invariants and on future changes respecting them.
- **Provider endpoints are undocumented.** A provider can change a response or a status mapping without notice; the failure is then a reading error, not a security boundary.
