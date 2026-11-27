# Observability

Cupo emits structured events through `os.Logger` under the subsystem `net.fnxlabs.cupo`, and signposts refresh work through `OSSignposter`. The facade is `CupoLog` (`Sources/CupoCore/Infrastructure/CupoLog.swift`).

## Categories

The five categories are `refresh`, `provider`, `storage`, `ui` and `process`. Each has its own `os.Logger` with that category name.

## Levels

`CupoLog.Level`: `debug`, `info`, `notice`, `error`, `fault`. Refresh success is logged at `debug`; refresh failure at `error`; storage decode failures at `fault`.

## Event fields

`CupoLog.event(_ level, _ name, provider:, errorCase:, count:, durationMs:, detail:)`.

- `name` (StaticString): the event name, logged `privacy: .public`.
- `provider` (ProviderKind?): the provider's raw value, logged `privacy: .public`.
- `errorCase` (String?): the `ProviderError.caseName`, logged `privacy: .public`.
- `count` (Int?): a count, logged `privacy: .public`.
- `durationMs` (Int?): a duration in milliseconds, logged `privacy: .public`.
- `detail` (String?): always logged `privacy: .private`.

`name`, the provider raw value, `errorCase`, `count` and `durationMs` are public. `detail` is private and must never contain a secret, a path under the home folder or a line of a log.

## Reading the log

```
log stream --predicate 'subsystem == "net.fnxlabs.cupo"' --level debug
```

## Privacy rules

- Never pass dynamic data that could contain a secret, a profile, a path under the home folder or a line of a log as a public field.
- `errorCase` is the `ProviderError` case name only (e.g. `needsAuthentication`, `network`, `rateLimited`), never `String(describing: error)` and never the associated message.
- `detail` is always private.

## Signposts

One `OSSignposter` interval named `refresh.pass` wraps a full refresh pass, and one named `provider.read` wraps each provider read. The two are never nested under the same name. No `emitEvent` calls carry strings.
