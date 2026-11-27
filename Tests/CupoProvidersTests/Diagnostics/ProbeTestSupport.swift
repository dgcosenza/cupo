import Foundation
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Hand-built readings and a scripted provider for the probe tests.
///
/// The readings are plain values, written out by hand, so the expected report text can be spelled out too.
/// Every reset is a whole number of seconds after `now`, so each countdown and ISO time is exact.
enum ProbeTestSupport {
    /// 2026-10-11T15:53:20Z.
    static let now = TestEnvironment.referenceNow

    /// A Codex-like reading: two standard windows, a plan, an account label and one fact.
    /// The five-hour reset is 4 h 05 m away (19:58:20Z); the weekly reset is 6 d 16 h away (2026-10-18T07:53:20Z).
    static func codexReading(label: String? = "person@example.com") -> ProviderReading {
        ProviderReading(
            windows: [
                QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.42,
                            resetsAt: now.addingTimeInterval(14_700), duration: 18_000),
                QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.61,
                            resetsAt: now.addingTimeInterval(576_000), duration: 604_800),
            ],
            planName: "Plus",
            accountLabel: label,
            facts: [UsageFact(label: "Credits", value: "Unlimited")],
            source: .liveAPI
        )
    }

    /// A reading with grouped windows, a note on each kind of window, a window with neither reset nor note,
    /// and two facts. The first window resets 9 h 12 m from now (2026-10-12T01:05:20Z).
    static func groupedReading() -> ProviderReading {
        ProviderReading(
            windows: [
                QuotaWindow(id: "model:flash", kind: .daily, title: "Gemini 2.5 Flash", group: "Gemini Models",
                            usedFraction: 0.25, resetsAt: now.addingTimeInterval(33_120), duration: 86_400),
                QuotaWindow(id: "model:pro", kind: .custom, title: "Gemini 2.5 Pro", group: "Gemini Models",
                            usedFraction: 0, resetsAt: nil, note: "Starts with your next request"),
                QuotaWindow(id: "session", kind: .fiveHour, title: "5-hour window", group: "Other models",
                            usedFraction: 1, resetsAt: nil, isDisabled: true, note: "Not applicable right now"),
                QuotaWindow(id: "bare", kind: .custom, title: "Bare", usedFraction: 0.5),
            ],
            planName: "Pro",
            facts: [
                UsageFact(label: "Usage by product", value: "Grok Build 98% · Grok Tasks 2%"),
                UsageFact(label: "Billing", value: "Shared with your other Grok products"),
            ],
            source: .cliBridge
        )
    }

    /// A reading from a local cache: no plan, no label, no facts, and a data date three hours old.
    static func cachedReading() -> ProviderReading {
        ProviderReading(
            windows: [QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.3,
                                  resetsAt: now.addingTimeInterval(200_000), duration: 604_800)],
            source: .localCache,
            dataAsOf: now.addingTimeInterval(-10_800)
        )
    }

    /// A reading without any window.
    static func emptyReading() -> ProviderReading {
        ProviderReading(windows: [], source: .manual)
    }

    /// A probe entry for a provider that returned `reading`, detected with `detection`.
    static func entry(
        _ kind: ProviderKind,
        reading: ProviderReading,
        detection: DetectionResult = .found("Signed in with ChatGPT.")
    ) -> ProbeEntry {
        ProbeEntry(kind: kind, name: ProviderCatalog.descriptor(for: kind).displayName,
                   detection: detection, outcome: .success(reading))
    }

    /// A probe entry for a provider that failed with `error`.
    static func entry(
        _ kind: ProviderKind,
        error: ProviderError,
        detection: DetectionResult = .notFound("Credentials not found in the keychain.")
    ) -> ProbeEntry {
        ProbeEntry(kind: kind, name: ProviderCatalog.descriptor(for: kind).displayName,
                   detection: detection, outcome: .failure(error))
    }

    /// One error of every case, with the sentence a provider would give for it.
    static let everyError: [ProviderError] = [
        .notInstalled("Codex is not signed in on this Mac."),
        .needsAuthentication("Claude Code is signed out. Open Claude Code to sign in."),
        .unavailable("This Claude sign-in does not include usage access."),
        .rateLimited(retryAfter: 120),
        .rateLimited(retryAfter: nil),
        .network("Claude Code is temporarily unavailable."),
        .invalidResponse("Codex sent a response Cupo could not read."),
    ]
}

/// What a scripted provider does when it is asked to fetch.
enum ProbeScript: Sendable {
    case reading(ProviderReading)
    case failure(ProviderError)
    /// Throws an error that is not a `ProviderError`, which no provider may do.
    case foreignError
}

/// An error that is not a `ProviderError`.
struct ProbeForeignError: Error {}

/// Records the calls a scripted provider receives, in order, so tests can check the order and the arguments.
final class ProbeCallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [String] = []
    private var accounts: [AgentAccount] = []

    /// Every call so far, such as "detect codex" or "fetch codex", in order.
    var recordedCalls: [String] {
        lock.withLock { calls }
    }

    /// The accounts passed to `fetchUsage`, in order.
    var fetchedAccounts: [AgentAccount] {
        lock.withLock { accounts }
    }

    func record(_ call: String) {
        lock.withLock { calls.append(call) }
    }

    func record(account: AgentAccount) {
        lock.withLock { accounts.append(account) }
    }
}

/// A provider that answers from a script and records every call it receives.
struct ProbeScriptedProvider: UsageProvider {
    let kind: ProviderKind
    let detection: DetectionResult
    let script: ProbeScript
    let log: ProbeCallLog

    func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        log.record("detect \(kind.rawValue)")
        return detection
    }

    func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        log.record("fetch \(kind.rawValue)")
        log.record(account: account)
        switch script {
        case .reading(let reading):
            return reading
        case .failure(let error):
            throw error
        case .foreignError:
            throw ProbeForeignError()
        }
    }
}
