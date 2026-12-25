# Concurrency readiness

Cupo builds in Swift 5 language mode (`Package.swift`, `swiftLanguageModes: [.v5]`). This document records how close the code is to Swift 6 language mode, measured without changing that setting. It is a snapshot, not a claim that a Swift 6 build succeeds: the warnings below are diagnostics that the compiler promises to make errors in Swift 6.

## How the measurement is made

Build once with complete concurrency checking on top of the normal toolchain settings:

```bash
bash Scripts/build.sh debug -Xswiftc -strict-concurrency=complete 2> /tmp/cupo-sc.log
```

`Scripts/build.sh` takes the configuration as its first positional argument, so `debug` must be passed before the `-Xswiftc` flags. The wrapper still builds with `-j 2`. To avoid stale incremental state when a worktree's `.build` was seeded from another checkout, add `--scratch-path <fresh directory>`.

The raw log also contains two harmless classes of warning that are **not** counted here: the linker's `search path '<path>/CommandLineTools/Developer/Library/Frameworks' not found` on this Command Line Tools install, and SwiftPM's `Stale file <file> located outside of the allowed root paths` when a build folder came from another checkout. Only diagnostics at a worktree source location (`/Sources/<file>.swift:line:column`) are counted, with duplicate emissions collapsed.

## Before and after

Counts are source-location warnings per target and kind. "Other" is a non-concurrency warning that happened to appear in the same build.

| Target | Sendable | Actor isolation | Global mutable state | Non-Sendable captures | Conformance isolation | Other |
| --- | --- | --- | --- | --- | --- | --- |
| **Before** (CupoCore) | 0 | 0 | 0 | 0 | 0 | 0 |
| **Before** (CupoProviders) | 0 | 0 | 0 | 0 | 0 | 2 (unreachable `catch`) |
| **Before** (CupoUI) | 0 | 0 | 2 | 0 | 5 | 0 |
| **Before** (Cupo, cupo-probe, CupoTestSupport, test targets) | 0 | 0 | 0 | 0 | 0 | 0 |
| **After** (CupoCore) | 0 | 0 | 0 | 0 | 0 | 0 |
| **After** (CupoProviders) | 0 | 0 | 0 | 0 | 0 | 0 |
| **After** (CupoUI) | 0 | 0 | 0 | 0 | 0 | 0 |
| **After** (Cupo, cupo-probe, CupoTestSupport, test targets) | 0 | 0 | 0 | 0 | 0 | 0 |

The two "Other" warnings were unreachable `catch` blocks in `DeepSeekKey.detect` and `OpenRouterKey.detect`: every throwing call in those blocks already used `try?`, so the `catch` could never run. They were removed without changing behaviour.

The four kinds the readiness pass looked for (`Sendable`, actor isolation, global mutable state and non-Sendable captures) have **no** occurrences in `CupoCore` or `CupoProviders` under complete checking. Those targets already keep shared mutable state in actors or behind locks, mark their value types `Sendable`, and isolate `AppModel` to the main actor. No file in either target needed a concurrency fix, and none used `nonisolated(unsafe)` or a new `@unchecked Sendable` to reach that state. Lane C12 brought the same result to the interface: the two formatter caches and the five `Equatable` conformances were the only remaining occurrences, and after the fixes the **After** rows hold zero warnings for every target.

## Remaining warnings: migration plan to Swift 6 language mode

The seven diagnostics that the interface pass left behind were all in `CupoUI`, and lane C12 fixed them: the five `Equatable` conformances were isolated to the main actor and the two formatter caches moved behind main-actor holders, each with the direction the migration plan called for. They had been left untouched by the earlier pass because its scope was `CupoCore` and `CupoProviders`, and because a UI-wide isolation change needed a visual verification pass of its own. The table below is the record of those seven and of the fixes that closed them.

| File | Warning | Direction for the migration |
| --- | --- | --- |
| `Sources/CupoUI/Components/WindowGaugeView.swift:85` | `GaugeFace` conforming to `Equatable` crosses into main-actor-isolated code (`#ConformanceIsolation`) | These are SwiftUI views used on the main actor. Isolate the `Equatable` conformance to `@MainActor`, or make the compared stored values nonisolated and `Sendable`. |
| `Sources/CupoUI/Components/WindowRowView.swift:107` | `RowBar`: `Equatable` conformance isolation | Same as above. |
| `Sources/CupoUI/Components/WindowRowView.swift:131` | `RowHeadline`: `Equatable` conformance isolation | Same as above. |
| `Sources/CupoUI/Dashboard/AgentCardView.swift:13` | `AgentCardView`: `Equatable` conformance isolation | Same as above. |
| `Sources/CupoUI/Dashboard/AgentSidebarRow.swift:6` | `AgentSidebarRow`: `Equatable` conformance isolation | Same as above. |
| `Sources/CupoUI/Dashboard/AgentCardSpeech.swift:18` | `ClockTimeText.formatters` is nonisolated global shared mutable state (`#MutableGlobalVariable`) | The dictionary is already guarded by a static `NSLock`. Move it behind an actor, or into a `@MainActor` holder if every call site is a view, instead of adding `@unchecked Sendable`. |
| `Sources/CupoUI/Detail/HistoryChartAxis.swift:62` | `HistoryChartAxis.formatters` is nonisolated global shared mutable state (`#MutableGlobalVariable`) | Same as above; the cache is already lock-guarded. |

No warnings remain in any target, including `CupoUI` after the fixes above.

The switch to the Swift 6 language mode is now a separate, single-line change that was **not** made in this lane: `swiftLanguageModes` in `Package.swift` goes from `[.v5]` to `[.v6]`. It stays deferred until that change is measured on its own and the full suite is re-run, and the migration order it would have followed (the five `Equatable` conformances first, then the two formatter caches) is done, so the switch has nothing left to fix first.
