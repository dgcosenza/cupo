import Foundation

// CONTRACT FILE — shared by every target. Additive changes only.

/// Everything Cupo persists. The engine talks to this protocol only, so it can
/// run against files (`FileAppStorage`), memory (`InMemoryAppStorage`) or a test double.
///
/// Implementations must be safe to call from any thread.
public protocol AppStorage: Sendable {
    /// The saved agents, or `nil` when nothing was ever saved (first launch).
    func loadAccounts() throws -> [AgentAccount]?
    func saveAccounts(_ accounts: [AgentAccount]) throws

    /// Last known snapshot per account. Empty when nothing was saved.
    func loadSnapshots() throws -> [UUID: UsageSnapshot]
    func saveSnapshots(_ snapshots: [UUID: UsageSnapshot]) throws

    /// Saved settings, or defaults when nothing was saved.
    func loadSettings() throws -> AppSettings
    func saveSettings(_ settings: AppSettings) throws

    /// Usage samples of one account, oldest first.
    func loadHistory(accountID: UUID) throws -> [HistoryPoint]
    func appendHistory(_ points: [HistoryPoint], accountID: UUID) throws
    func deleteHistory(accountID: UUID) throws

    func loadNotificationLedger() throws -> NotificationLedger
    func saveNotificationLedger(_ ledger: NotificationLedger) throws

    /// Sentences for the user about saved data that was left out while loading (for example
    /// agents whose record could not be read). Returns each notice once: the list is emptied
    /// by the call. The engine shows them after loading.
    func consumeLoadNotices() -> [String]

    /// The folder this storage keeps its files in, or `nil` for storage that has none.
    func dataFolderURL() -> URL?

    /// The saved token ledger as an opaque document, or `nil` when none was saved.
    func loadTokenLedger() throws -> Data?
    func saveTokenLedger(_ data: Data) throws
}

public extension AppStorage {
    /// Storage that never leaves data out has nothing to report.
    func consumeLoadNotices() -> [String] { [] }

    // The token ledger (per-hour token counts and how far each log was read) is a cache that can
    // always be rebuilt from the agents’ own logs, so storage that does not keep it loses nothing.
    func dataFolderURL() -> URL? { nil }
    func loadTokenLedger() throws -> Data? { nil }
    func saveTokenLedger(_ data: Data) throws {}
}

/// Volatile storage for demo mode and tests.
/// Invariant: every document is read and written only inside `locked(_:)`, which holds `lock`.
public final class InMemoryAppStorage: AppStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var accounts: [AgentAccount]?
    private var snapshots: [UUID: UsageSnapshot] = [:]
    private var settings = AppSettings()
    private var history: [UUID: [HistoryPoint]] = [:]
    private var ledger = NotificationLedger()
    private var tokenLedger: Data?

    /// - Parameter accounts: pass `nil` to simulate a first launch.
    public init(accounts: [AgentAccount]? = nil, settings: AppSettings = AppSettings()) {
        self.accounts = accounts
        self.settings = settings
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    public func loadAccounts() throws -> [AgentAccount]? { locked { accounts } }
    public func saveAccounts(_ accounts: [AgentAccount]) throws { locked { self.accounts = accounts } }

    public func loadSnapshots() throws -> [UUID: UsageSnapshot] { locked { snapshots } }
    public func saveSnapshots(_ snapshots: [UUID: UsageSnapshot]) throws { locked { self.snapshots = snapshots } }

    public func loadSettings() throws -> AppSettings { locked { settings } }
    public func saveSettings(_ settings: AppSettings) throws { locked { self.settings = settings } }

    public func loadHistory(accountID: UUID) throws -> [HistoryPoint] { locked { history[accountID] ?? [] } }
    public func appendHistory(_ points: [HistoryPoint], accountID: UUID) throws {
        locked { history[accountID, default: []].append(contentsOf: points) }
    }
    public func deleteHistory(accountID: UUID) throws { locked { history[accountID] = nil } }

    public func loadNotificationLedger() throws -> NotificationLedger { locked { ledger } }
    public func saveNotificationLedger(_ ledger: NotificationLedger) throws { locked { self.ledger = ledger } }

    public func loadTokenLedger() throws -> Data? { locked { tokenLedger } }
    public func saveTokenLedger(_ data: Data) throws { locked { tokenLedger = data } }
}
