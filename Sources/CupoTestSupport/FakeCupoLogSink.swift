import Foundation
import CupoCore

/// A `CupoLogSink` that records every event it receives.
public final class FakeCupoLogSink: CupoLogSink, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [CupoLog.Event] = []

    public var events: [CupoLog.Event] {
        lock.withLock { stored }
    }

    public init() {}

    public func event(
        _ level: CupoLog.Level,
        _ name: StaticString,
        provider: ProviderKind? = nil,
        errorCase: String? = nil,
        count: Int? = nil,
        durationMs: Int? = nil,
        detail: String? = nil
    ) {
        let recorded = CupoLog.Event(
            level: level,
            name: String(describing: name),
            provider: provider,
            errorCase: errorCase,
            count: count,
            durationMs: durationMs,
            detail: detail
        )
        lock.withLock { stored.append(recorded) }
    }
}
