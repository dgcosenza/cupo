import Foundation

// CONTRACT FILE — shared by every target. Additive changes only.

/// Where a reading came from. Shown to the user so stale local data is never mistaken for live data.
public enum SnapshotSource: String, Codable, Sendable {
    /// Fetched just now from the provider’s own HTTPS endpoint.
    case liveAPI
    /// Obtained by running the provider’s official command-line tool.
    case cliBridge
    /// Read from a cache file the provider’s own app keeps on disk.
    case localCache
    /// Entered by the user.
    case manual
    /// Synthetic data used in demo mode.
    case demo
}

/// What a provider returns for one account when a fetch succeeds.
public struct ProviderReading: Sendable, Equatable {
    public var windows: [QuotaWindow]
    /// Human-readable plan, e.g. "Pro", "Plus", "SuperGrok".
    public var planName: String?
    /// Account identity reported by the provider (usually an e-mail address). Hidden by default in the UI.
    public var accountLabel: String?
    public var facts: [UsageFact]
    public var source: SnapshotSource
    /// When the provider produced the data, if it differs from "now" (local caches).
    public var dataAsOf: Date?

    public init(
        windows: [QuotaWindow],
        planName: String? = nil,
        accountLabel: String? = nil,
        facts: [UsageFact] = [],
        source: SnapshotSource,
        dataAsOf: Date? = nil
    ) {
        self.windows = windows
        self.planName = planName
        self.accountLabel = accountLabel
        self.facts = facts
        self.source = source
        self.dataAsOf = dataAsOf
    }
}

/// Why a provider could not produce a reading. Every case carries a short,
/// user-presentable English sentence that never contains secrets.
public enum ProviderError: Error, Sendable, Equatable {
    /// The tool or its credential store is not present on this Mac.
    case notInstalled(String)
    /// Signed out, or the session expired and only the official tool can renew it.
    case needsAuthentication(String)
    /// Signed in, but the account has no quota to report (wrong plan, API-key mode, no license…).
    case unavailable(String)
    /// The provider asked us to slow down.
    case rateLimited(retryAfter: TimeInterval?)
    /// Transport-level failure (offline, DNS, timeout, 5xx).
    case network(String)
    /// The provider answered with something we could not interpret.
    case invalidResponse(String)

    /// The user-presentable sentence for this error. Every sentence is filtered before it is returned, so a message that
    /// a provider built from a response body cannot carry a credential into the interface, a report or a log.
    public var message: String {
        switch self {
        case .notInstalled(let m), .needsAuthentication(let m), .unavailable(let m),
             .network(let m), .invalidResponse(let m):
            return SecretRedactor.redact(m)
        case .rateLimited(let retryAfter):
            // The delay comes from a server header: never convert it without checking it first.
            if let seconds = HTTPResponse.sanitizedRetryAfter(retryAfter), seconds >= 1 {
                // Interpolated as text so the number is not regrouped by the locale ("3.600").
                let count = String(Int(seconds.rounded()))
                return SecretRedactor.redact(String(localized: "The provider asked Cupo to wait \(count) seconds before retrying."))
            }
            return SecretRedactor.redact(String(localized: "The provider asked Cupo to slow down. It will retry shortly."))
        }
    }

    /// `true` for conditions that usually clear on their own and justify a quick retry.
    public var isTransient: Bool {
        switch self {
        case .network, .rateLimited: return true
        case .notInstalled, .needsAuthentication, .unavailable, .invalidResponse: return false
        }
    }

    /// The name of the case, without its associated value.
    public var caseName: String {
        switch self {
        case .notInstalled: return "notInstalled"
        case .needsAuthentication: return "needsAuthentication"
        case .unavailable: return "unavailable"
        case .rateLimited: return "rateLimited"
        case .network: return "network"
        case .invalidResponse: return "invalidResponse"
        }
    }
}

/// The outcome of the most recent refresh attempt for an account.
public enum SnapshotStatus: Codable, Sendable, Equatable {
    case ok
    case needsAuthentication(String)
    case unavailable(String)
    case failed(String)

    public var isOK: Bool {
        if case .ok = self { return true }
        return false
    }

    /// The message to show, or `nil` when everything is fine.
    public var message: String? {
        switch self {
        case .ok: return nil
        case .needsAuthentication(let m), .unavailable(let m), .failed(let m): return m
        }
    }

    /// Maps a provider failure onto the status shown in the UI.
    public init(_ error: ProviderError) {
        switch error {
        case .needsAuthentication(let m): self = .needsAuthentication(m)
        case .notInstalled(let m), .unavailable(let m): self = .unavailable(m)
        case .rateLimited, .network, .invalidResponse: self = .failed(error.message)
        }
    }
}

/// Everything Cupo knows about one account’s usage at a point in time.
/// Persisted so the app shows the last known state instantly at launch.
public struct UsageSnapshot: Codable, Sendable, Equatable, Identifiable {
    public var accountID: UUID
    /// When the most recent attempt (successful or not) finished.
    public var fetchedAt: Date
    /// When `windows` were last obtained successfully. `nil` if never.
    public var lastSuccessAt: Date?
    /// When the provider produced the data, if it reported that separately.
    public var dataAsOf: Date?
    /// Outcome of the most recent attempt. Windows from the last success are kept on failure.
    public var status: SnapshotStatus
    public var source: SnapshotSource
    public var planName: String?
    public var accountLabel: String?
    public var windows: [QuotaWindow]
    public var facts: [UsageFact]

    public var id: UUID { accountID }

    public init(
        accountID: UUID,
        fetchedAt: Date,
        lastSuccessAt: Date? = nil,
        dataAsOf: Date? = nil,
        status: SnapshotStatus,
        source: SnapshotSource,
        planName: String? = nil,
        accountLabel: String? = nil,
        windows: [QuotaWindow] = [],
        facts: [UsageFact] = []
    ) {
        self.accountID = accountID
        self.fetchedAt = fetchedAt
        self.lastSuccessAt = lastSuccessAt
        self.dataAsOf = dataAsOf
        self.status = status
        self.source = source
        self.planName = planName
        self.accountLabel = accountLabel
        self.windows = windows
        self.facts = facts
    }

    /// The instant the window data describes: the provider’s timestamp if any, else the last success.
    public var effectiveDataDate: Date? { dataAsOf ?? lastSuccessAt }
}

/// One sample of a window’s usage, recorded after a successful refresh. Feeds charts and forecasts.
public struct HistoryPoint: Codable, Sendable, Hashable {
    public var windowID: String
    public var timestamp: Date
    public var usedFraction: Double
    /// The window’s reset time at the moment of sampling; identifies which period the sample belongs to.
    public var resetsAt: Date?

    public init(windowID: String, timestamp: Date, usedFraction: Double, resetsAt: Date? = nil) {
        self.windowID = windowID
        self.timestamp = timestamp
        self.usedFraction = QuotaWindow.clamp(usedFraction)
        self.resetsAt = resetsAt
    }

    // Decoding clamps like the initializer does.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        windowID = try c.decode(String.self, forKey: .windowID)
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        usedFraction = QuotaWindow.clamp(try c.decode(Double.self, forKey: .usedFraction))
        resetsAt = try c.decodeIfPresent(Date.self, forKey: .resetsAt)
    }
}

/// Result of a provider’s cheap, offline check for "is this agent set up on this Mac?".
public struct DetectionResult: Sendable, Equatable {
    public var isDetected: Bool
    /// One short sentence, e.g. "Signed in — credentials found in ~/.codex".
    public var summary: String

    public init(isDetected: Bool, summary: String) {
        self.isDetected = isDetected
        self.summary = summary
    }

    public static func notFound(_ summary: String) -> DetectionResult {
        DetectionResult(isDetected: false, summary: summary)
    }

    public static func found(_ summary: String) -> DetectionResult {
        DetectionResult(isDetected: true, summary: summary)
    }
}
