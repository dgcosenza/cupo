import Foundation
import CupoCore

/// Fakes for every capability a provider uses, together with the clock that drives them.
public struct TestParts {
    /// The fake HTTP client.
    public let http: FakeHTTPClient
    /// The in-memory file system.
    public let files: InMemoryFileAccess
    /// The fake keychain.
    public let keychain: FakeKeychain
    /// The fake process runner.
    public let processes: FakeProcessRunner
    /// The clock every fake reads through `environment`.
    public let clock: TestClock
    /// Deterministic random source, 0..<1. Defaults to 1 (max) unless a test overrides it.
    public let randomUnit: @Sendable () -> Double
    /// Synthetic process environment variables visible to providers in tests.
    public var environmentVariables: [String: String]

    /// A `ProviderEnvironment` over these fakes. Its home is `TestEnvironment.home`, and its `now` reads `clock` at each call.
    public var environment: ProviderEnvironment {
        let clock = self.clock
        let randomUnit = self.randomUnit
        return ProviderEnvironment(
            http: http,
            files: files,
            keychain: keychain,
            processes: processes,
            homeDirectory: TestEnvironment.home,
            now: { clock.now },
            randomUnit: randomUnit,
            environmentVariables: environmentVariables
        )
    }
}

/// Factory for fresh, deterministic test fakes.
public enum TestEnvironment {
    /// The fake home directory, `/Users/tester`.
    public static let home = URL(fileURLWithPath: "/Users/tester")
    /// 2026-10-11T15:53:20Z.
    public static let referenceNow = Date(timeIntervalSince1970: 1_791_734_000)

    /// New fakes whose clock starts at `now`.
    public static func make(
        now: Date = referenceNow,
        randomUnit: @escaping @Sendable () -> Double = { 1 },
        environmentVariables: [String: String] = [:]
    ) -> TestParts {
        TestParts(
            http: FakeHTTPClient(),
            files: InMemoryFileAccess(),
            keychain: FakeKeychain(),
            processes: FakeProcessRunner(),
            clock: TestClock(now),
            randomUnit: randomUnit,
            environmentVariables: environmentVariables
        )
    }
}

/// A clock that only moves when the test moves it. Invariant: `current` is read and written only under `lock`.
public final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    /// Starts the clock at `now`.
    public init(_ now: Date) {
        current = now
    }

    /// The current instant. Assigning sets it exactly.
    public var now: Date {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    /// Moves the clock by `seconds`; a negative value moves it back.
    public func advance(by seconds: TimeInterval) {
        lock.withLock {
            current = current.addingTimeInterval(seconds)
        }
    }
}
