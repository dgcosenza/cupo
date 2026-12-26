import Foundation
import Observation

/// The app’s state: the accounts, their latest snapshots and the refresh schedule.
///
/// Lifecycle, account editing, refreshing and persistence live in extensions in this folder. Every
/// observed property is written only by the writers below, because `private(set)` is file-scoped.
@MainActor @Observable
public final class AppModel {
    // MARK: Observed state

    /// Every saved agent, always normalized: sorted, with `sortIndex` equal to the position.
    public private(set) var accounts: [AgentAccount] = []
    /// Latest snapshot per account. Only accounts in `accounts` have entries.
    public private(set) var snapshots: [UUID: UsageSnapshot] = [:]
    /// Accounts with a refresh in flight.
    public private(set) var refreshingAccountIDs: Set<UUID> = []
    /// `true` once the saved state has been read and the agents have been looked for.
    public private(set) var hasLoaded = false
    /// The agents that discovery found and the user has not answered yet, in catalog order: providers, then templates.
    /// Empty when there is nothing to ask. `pendingDiscoveryScope` says why they are asked.
    public private(set) var pendingDiscovery: [DiscoveredAgent] = []
    /// `.firstLaunch` or `.newSinceLastOffer`: why `pendingDiscovery` is filled. `nil` when nothing is pending.
    public private(set) var pendingDiscoveryScope: DiscoveryScope?
    /// The storage failures and load notices in force, as short English sentences, or `nil` when storage is healthy.
    public private(set) var lastStorageError: String?
    /// `true` when another running copy of Cupo holds the data folder. This copy then neither reads, refreshes nor saves.
    public private(set) var isDataFolderInUse = false
    /// User preferences. Assigning a changed value saves it.
    public var settings = AppSettings() {
        didSet {
            guard !isLoadingSettings, settings != oldValue else { return }
            persistSettings()
        }
    }
    /// Receives the events one refresh planned, on the main actor. Not called when a refresh plans none.
    @ObservationIgnored public var notificationHandler: (@MainActor ([UsageNotificationEvent]) -> Void)?

    /// The providers that read usage. Fixed for the lifetime of the model.
    public let registry: ProviderRegistry
    /// `true` when the model runs on synthetic demo data.
    public let isDemo: Bool

    // MARK: Collaborators and bookkeeping (not observed)

    @ObservationIgnored let storage: any AppStorage
    @ObservationIgnored let environment: ProviderEnvironment
    @ObservationIgnored let tickInterval: TimeInterval
    /// The readers that count tokens in the agents’ local session logs. Empty when token counting is off.
    public let tokenLogs: TokenLogRegistry
    /// Counts the tokens of the logs for the windows of each successful reading. Shared by every refresh.
    @ObservationIgnored let tokenLedger: TokenLedger
    /// The catch-up counts that run now, at most one per account: each one counts again until a backlog of logs is read
    /// (E4.2). Removed when it ends, when its account is deleted and by `prepareForTermination()`.
    @ObservationIgnored var catchUpCounts: [UUID: Task<Void, Never>] = [:]
    /// The reading generation a catch-up count belongs to. A later reading bumps `tokenFigureEpoch`, and the older count
    /// then keeps its figures to itself.
    @ObservationIgnored var catchUpEpoch: [UUID: UInt64] = [:]
    /// How many readings have asked for token figures for each account. A catch-up count writes only while this is still
    /// the generation it started in.
    @ObservationIgnored var tokenFigureEpoch: [UUID: UInt64] = [:]
    /// Hook run at the start of a catch-up count before it touches the ledger. `nil` in production; tests use it to hold a
    /// catch-up deterministically without racing on task scheduling.
    @ObservationIgnored var beforeCatchUp: (@MainActor @Sendable (UUID) async -> Void)?
    /// `true` once `prepareForTermination()` has run. No catch-up count starts or goes on after that.
    @ObservationIgnored var isTerminating = false
    /// The figures of a catch-up count that finished while a refresh of its account was in flight. That refresh stores a new
    /// snapshot, which the figures then go into (`completeAttempt`); the attempt's end drops them.
    @ObservationIgnored var pendingTokenFigures: [UUID: PendingTokenFigures] = [:]
    /// The folder Cupo keeps its files in, or `nil` when the storage has none (demo mode).
    public var dataFolderURL: URL? { storage.dataFolderURL() }
    @ObservationIgnored var loadTask: Task<Void, Never>?
    @ObservationIgnored var schedulerTask: Task<Void, Never>?
    /// `false` after `stop()`. A `start()` still waiting for its load checks it before it starts the scheduler.
    @ObservationIgnored var isSchedulingRequested = false
    /// Refreshes started for accounts that were edited, added or copied. Kept so that deletion can cancel them and tests can await them.
    @ObservationIgnored var editRefreshTasks: [UUID: Task<Void, Never>] = [:]
    /// Refreshes the scheduler started and has not finished. Their number is capped at `maximumConcurrentRefreshes`.
    @ObservationIgnored var backgroundRefreshes: [UUID: Task<Void, Never>] = [:]
    /// The provider reads that may run at once, whichever refresh asks for one. Never more than `maximumConcurrentRefreshes`
    /// hold a slot; the rest wait in a first-in, first-out line.
    @ObservationIgnored let readSlots = ReadSlots(capacity: AppModel.maximumConcurrentRefreshes)
    /// The longest one provider call may take before the engine stops waiting for it, so one call that never answers
    /// cannot hold an account, and with it the schedule, for good.
    @ObservationIgnored var fetchDeadline: Duration = .seconds(120)
    /// The longest a refresh waits for its token figures. Counting never delays a refresh beyond this: a reading whose
    /// count is not ready is published without token figures, and the count goes on in the ledger for the next refresh.
    @ObservationIgnored var tokenCountingDeadline: Duration = .seconds(20)
    /// Sentences about saved data that was left out while loading. They stay in force for the rest of the run.
    @ObservationIgnored var loadNotices: [String] = []
    @ObservationIgnored var lastAttemptAt: [UUID: Date] = [:]
    @ObservationIgnored var consecutiveFailures: [UUID: Int] = [:]
    @ObservationIgnored var lastErrors: [UUID: ProviderError] = [:]
    /// Stable jitter unit per account, applied to transient backoff so the schedule does not change between ticks.
    @ObservationIgnored var backoffRandomUnit: [UUID: Double] = [:]
    /// Per-account circuit breakers that skip provider reads while a provider keeps failing.
    @ObservationIgnored var circuitBreakers: [UUID: CircuitBreaker] = [:]
    /// Coalesces wake refreshes so a burst of wake notifications triggers one pass.
    @ObservationIgnored var wakeRefreshInFlight = false
    /// Bumped whenever a field that changes what a refresh reads is edited.
    @ObservationIgnored var configRevisions: [UUID: Int] = [:]
    /// The token of the attempt that owns each account’s in-flight mark.
    @ObservationIgnored var attemptTokens: [UUID: UUID] = [:]
    @ObservationIgnored var historyCache: [UUID: [HistoryPoint]] = [:]
    /// Per-account history pre-partitioned by `windowID` and sorted oldest-first, invalidated whenever `historyCache[id]` changes.
    @ObservationIgnored var historyByWindowCache: [UUID: [String: [HistoryPoint]]] = [:]
    /// Samples that a failed write left out of storage, kept so that the next append writes them too.
    @ObservationIgnored var pendingHistoryAppends: [UUID: [HistoryPoint]] = [:]
    @ObservationIgnored var unreadableHistory: Set<UUID> = []
    @ObservationIgnored var ledger = NotificationLedger()
    /// `true` while the stored settings are being copied in, so that the copy is not written back.
    @ObservationIgnored var isLoadingSettings = false
    @ObservationIgnored var unreadableFiles: Set<PersistedFile> = []

    /// The saved files this run could not read. Writing one of them would replace data this run never saw.
    enum PersistedFile: Hashable {
        case accounts
        case settings
        case ledger
    }

    /// Storage failures that no later successful write of the same target has resolved, oldest first.
    @ObservationIgnored private var unresolvedStorageFailures: [StorageFailure] = []

    /// A saved file, or the history of one account, whose reads and writes can fail.
    enum StorageTarget: Hashable {
        case accounts
        case settings
        case ledger
        case snapshots
        case history(UUID)
    }

    /// A storage failure that is still in force, with the sentence that describes it.
    private struct StorageFailure {
        let target: StorageTarget
        let message: String
    }

    // MARK: Initialisation

    /// Creates an idle model. Nothing is read until `start()`, which must run before the model is changed.
    public convenience init(registry: ProviderRegistry, storage: any AppStorage, environment: ProviderEnvironment,
                            isDemo: Bool = false, tickInterval: TimeInterval = 15,
                            tokenLogs: TokenLogRegistry = TokenLogRegistry()) {
        self.init(registry: registry, storage: storage, environment: environment, isDemo: isDemo,
                  tickInterval: tickInterval, tokenLogs: tokenLogs, tokenLimits: TokenLedger.Limits())
    }

    /// The same model with the token ledger’s bounds given, so that tests can make a backlog with small logs.
    init(registry: ProviderRegistry, storage: any AppStorage, environment: ProviderEnvironment,
         isDemo: Bool, tickInterval: TimeInterval, tokenLogs: TokenLogRegistry, tokenLimits: TokenLedger.Limits) {
        self.registry = registry
        self.storage = storage
        self.environment = environment
        self.isDemo = isDemo
        self.tickInterval = tickInterval
        self.tokenLogs = tokenLogs
        tokenLedger = TokenLedger(storage: storage, environment: environment, limits: tokenLimits)
    }

    // MARK: Reading

    /// The injected clock. All time-dependent logic reads this, never `Date()`.
    public var now: Date { environment.now() }

    /// The account with `id`, or `nil` when it does not exist.
    public func account(id: UUID) -> AgentAccount? {
        accounts.first { $0.id == id }
    }

    /// The latest snapshot of the account, or `nil` when it has never been refreshed.
    public func snapshot(for id: UUID) -> UsageSnapshot? {
        snapshots[id]
    }

    /// The account’s windows as they should be shown at `now`: a window whose reset has passed is empty.
    public func displayWindows(for id: UUID, at now: Date) -> [QuotaWindow] {
        (snapshots[id]?.windows ?? []).map { $0.projected(at: now) }
    }

    /// Whether a refresh of the account is in flight.
    public func isRefreshing(_ id: UUID) -> Bool {
        refreshingAccountIDs.contains(id)
    }

    /// The usage samples of one window of the account, oldest first. Empty for an unknown account.
    public func history(for id: UUID, windowID: String) -> [HistoryPoint] {
        guard account(id: id) != nil else { return [] }
        return cachedHistoryByWindow(for: id)[windowID] ?? []
    }

    // MARK: Writers for the observed state

    /// Replaces every account. The scheduler follows at once: it runs while an enabled account exists, and not otherwise (E4.3).
    func replaceAccounts(_ value: [AgentAccount]) {
        accounts = value
        reconcileScheduler()
    }

    func replaceSnapshots(_ value: [UUID: UsageSnapshot]) {
        snapshots = value
    }

    func setSnapshot(_ snapshot: UsageSnapshot) {
        snapshots[snapshot.accountID] = snapshot
    }

    func setRefreshing(_ id: UUID, _ isRefreshing: Bool) {
        if isRefreshing {
            refreshingAccountIDs.insert(id)
        } else {
            refreshingAccountIDs.remove(id)
        }
    }

    func finishLoading() {
        hasLoaded = true
    }

    func replacePendingDiscovery(_ agents: [DiscoveredAgent], scope: DiscoveryScope?) {
        pendingDiscovery = agents
        pendingDiscoveryScope = scope
    }

    /// Records a failed read or write of `target` as a short sentence. Failures never crash the app. The newest
    /// unresolved failure is the one shown.
    func reportStorageError(_ message: String, for target: StorageTarget) {
        unresolvedStorageFailures.removeAll { $0.target == target }
        unresolvedStorageFailures.append(StorageFailure(target: target, message: message))
        refreshStorageErrorMessage()
    }

    /// Records a successful read or write of `target`. Failures of other targets stay in force.
    func clearStorageError(for target: StorageTarget) {
        unresolvedStorageFailures.removeAll { $0.target == target }
        refreshStorageErrorMessage()
    }

    /// Recomputes `lastStorageError`: the load notices come first, then the newest failure no later write has resolved.
    /// A save that succeeds therefore never removes a notice about data that was left out.
    func refreshStorageErrorMessage() {
        let messages = loadNotices + (unresolvedStorageFailures.last.map { [$0.message] } ?? [])
        lastStorageError = messages.isEmpty ? nil : messages.joined(separator: " ")
    }

    /// Marks the data folder as held by another copy. Nothing is read, refreshed or saved from now on.
    func markDataFolderInUse() {
        isDataFolderInUse = true
    }
}
