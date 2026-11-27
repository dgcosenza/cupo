import Foundation

// CONTRACT FILE — shared by every target. Additive changes only.

/// Reads the usage windows of one kind of agent.
///
/// Implementations are stateless value types. They receive every capability
/// through `ProviderEnvironment`, never log or persist secrets, and never
/// write to another tool’s credential store.
public protocol UsageProvider: Sendable {
    var kind: ProviderKind { get }

    /// Cheap, offline check used by onboarding and the "Add Agent" gallery:
    /// is this agent installed and signed in on this Mac? Must not hit the network
    /// and must not launch helper processes other than `/usr/bin/security`.
    func detect(in environment: ProviderEnvironment) async -> DetectionResult

    /// Fetches the account’s current usage windows.
    /// Throws `ProviderError` for every failure. The only other error allowed through is
    /// `CancellationError`, when the calling task was cancelled; the engine records no outcome for it.
    func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading
}

/// The set of providers available to the app, keyed by kind.
public struct ProviderRegistry: Sendable {
    private let providers: [ProviderKind: any UsageProvider]

    public init(_ providers: [any UsageProvider]) {
        var map: [ProviderKind: any UsageProvider] = [:]
        for provider in providers {
            map[provider.kind] = provider
        }
        self.providers = map
    }

    public func provider(for kind: ProviderKind) -> (any UsageProvider)? {
        providers[kind]
    }

    /// Registered kinds in `ProviderKind.allCases` order.
    public var kinds: [ProviderKind] {
        ProviderKind.allCases.filter { providers[$0] != nil }
    }
}

/// A notification-worthy change detected between two snapshots of the same account.
public struct UsageNotificationEvent: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// Usage rose to or past a configured threshold (percent used, 1...100).
        case thresholdCrossed(percentUsed: Int)
        /// The window started a fresh period.
        case windowReset
        /// At the recent pace the window runs out at `runsOutAt`, before it resets.
        case paceWarning(runsOutAt: Date)
    }

    public var kind: Kind
    public var accountID: UUID
    public var accountName: String
    public var windowID: String
    public var windowTitle: String
    public var windowGroup: String?
    /// Usage after the change, `0...1`.
    public var usedFraction: Double
    public var resetsAt: Date?
    /// Stable de-duplication key: the same event for the same period always has the same id.
    public var id: String

    public init(
        kind: Kind,
        accountID: UUID,
        accountName: String,
        windowID: String,
        windowTitle: String,
        windowGroup: String? = nil,
        usedFraction: Double,
        resetsAt: Date? = nil,
        id: String
    ) {
        self.kind = kind
        self.accountID = accountID
        self.accountName = accountName
        self.windowID = windowID
        self.windowTitle = windowTitle
        self.windowGroup = windowGroup
        self.usedFraction = QuotaWindow.clamp(usedFraction)
        self.resetsAt = resetsAt
        self.id = id
    }
}
