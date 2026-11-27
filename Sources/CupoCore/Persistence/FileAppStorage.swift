import Foundation
import os

/// Storage whose data folder one running copy of Cupo can hold at a time.
protocol DataFolderClaiming: AnyObject {
    /// Takes the folder for this copy. `false` when another running copy already holds it.
    func claimDataFolder() -> Bool
}

/// The file-based `AppStorage`: one JSON document per kind of data, all in one folder.
///
/// Invariant: `folderLock`, `remembered`, `pendingNotices`, `noticedDocuments` and `historyGrowth` are guarded by `lock`.
/// Documents are replaced atomically and stay owner-only. A document that exists but cannot be
/// decoded is moved aside as `<name>.corrupt-<unix seconds>`; it is never deleted or overwritten.
/// In a list or map such as the accounts, an entry that cannot be decoded is skipped instead, and the
/// original bytes are kept under that quarantine name before the document is saved over.
///
/// The usage history of each account is a line-delimited file (`history/<uuid>.jsonl`) that grows by appending. It is
/// compacted when it is first used in a run and whenever it has grown by more than `compactionGrowth` lines.
///
/// The home folder of another agent tool (`~/.claude`, `~/.codex`, `~/.grok`, `~/.gemini`) is only ever read:
/// nothing is written, moved or copied there. A settings file that holds none of Cupo’s keys is never replaced.
public final class FileAppStorage: AppStorage, DataFolderClaiming, @unchecked Sendable {
    /// The folder that holds every document. It is created on the first write, never on a read.
    public let directory: URL

    /// History points older than this, measured from the clock, are dropped when history is appended (45 days).
    public static let historyRetention: TimeInterval = 45 * 24 * 60 * 60

    /// The most history points kept per account. The oldest are dropped first.
    public static let maxHistoryPointsPerAccount = 6000

    /// A history file is compacted once more than this many lines have been appended since its last compaction.
    static let compactionGrowth = 500

    /// The home folders of the agent tools Cupo reads, relative to the user’s home directory.
    private static let toolHomeNames = [".claude", ".codex", ".grok", ".gemini"]

    /// The keys of `AppSettings` in a saved settings file. A settings file that has none of them belongs to another tool.
    static let settingsKeys: Set<String> = [
        "refreshIntervalSeconds", "displayMode", "appearance", "clockFormat", "menuBarStyle", "menuBarAccountID",
        "notificationsEnabled", "warningThresholds", "notifyOnReset", "notifyOnPace", "showDockBadge",
        "hideAccountLabels", "showDockIcon", "launchAtLogin", "hasCompletedOnboarding", "offeredProviders",
        "offeredTemplates",
    ]
    /// The key of a notification ledger.
    static let ledgerKeys: Set<String> = ["delivered"]

    static let logger = Logger(subsystem: "net.fnxlabs.cupo", category: "persistence")

    let lock = NSLock()
    let files: PersistedFiles
    let store: JSONDocumentStore
    let clock: @Sendable () -> Date
    /// Held once `claimDataFolder` succeeded. Released when the storage is released.
    private var folderLock: FolderLock?
    /// The documents as this storage last read or wrote them, so a removed data folder can be rebuilt.
    private var remembered = RememberedDocuments()
    /// Sentences about saved data left out while loading, not yet returned by `consumeLoadNotices`.
    private var pendingNotices: [String] = []
    /// The documents a notice has already been queued for.
    private var noticedDocuments: Set<String> = []
    /// Lines appended to each account’s history since its last compaction. Absent until the history is first compacted in this run.
    var historyGrowth: [UUID: Int] = [:]

    /// Creates storage in `directory`; `now` supplies the clock for retention and quarantine names.
    public convenience init(directory: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(directory: directory, now: now, homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// Lets the tests name a home folder of their own, so the tool-home rule can be checked without the real one.
    init(directory: URL, now: @escaping @Sendable () -> Date, homeDirectory: URL) {
        self.directory = directory
        files = PersistedFiles(directory: directory)
        clock = now
        store = JSONDocumentStore(clock: now,
                                  mayChangeFiles: !Self.isToolHome(directory, homeDirectory: homeDirectory))
    }

    /// `$CUPO_DATA_DIR` when it is set and not blank, otherwise `~/Library/Application Support/Cupo`.
    public static func defaultDirectory() -> URL {
        resolvedDefaultDirectory(environment: ProcessInfo.processInfo.environment,
                                 homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// The folder that holds every document of this storage.
    public func dataFolderURL() -> URL? {
        directory
    }

    /// Takes the data folder for this copy of Cupo. Returns `false` when another running copy holds it, in which case
    /// this copy must not read or write the folder. A folder that cannot be locked is not treated as held.
    public func claimDataFolder() -> Bool {
        lock.withLock {
            guard folderLock == nil, store.mayChangeFiles else { return true }
            do {
                try store.ensureDirectory(directory)
            } catch {
                return true
            }
            switch FolderLock.acquire(in: directory) {
            case .acquired(let claim):
                folderLock = claim
                return true
            case .heldElsewhere:
                return false
            case .unavailable:
                return true
            }
        }
    }

    /// The saved agents, or `nil` when nothing was ever saved. A saved empty list is not `nil`, and an agent that
    /// cannot be decoded is left out of the list, so the others are still read.
    public func loadAccounts() throws -> [AgentAccount]? {
        try lock.withLock {
            let accounts = try store.read(from: files.accounts, report: noticeFor(.agents), decode: EntryDecoders.accounts)
            if let accounts {
                remembered.accounts = accounts
            }
            return accounts
        }
    }

    /// Replaces the saved agents with `accounts`, exactly as given.
    public func saveAccounts(_ accounts: [AgentAccount]) throws {
        try lock.withLock {
            try restoreMissingDocuments(except: .accounts)
            try store.replace(accounts, at: files.accounts, decode: EntryDecoders.accounts)
            remembered.accounts = accounts
        }
    }

    /// The last known snapshot per account, or an empty dictionary when nothing was saved. A snapshot that cannot be
    /// decoded is left out, so the others are still read.
    public func loadSnapshots() throws -> [UUID: UsageSnapshot] {
        try lock.withLock {
            let snapshots = try store.read(from: files.snapshots, report: noticeFor(.usageReadings), decode: EntryDecoders.snapshots)
            return snapshots ?? [:]
        }
    }

    /// Replaces the stored snapshots with exactly `snapshots`.
    public func saveSnapshots(_ snapshots: [UUID: UsageSnapshot]) throws {
        try lock.withLock {
            try restoreMissingDocuments(except: .snapshots)
            try store.replace(SnapshotDocument(snapshots), at: files.snapshots, decode: EntryDecoders.snapshots)
        }
    }

    /// The saved settings, or the defaults when nothing was saved.
    public func loadSettings() throws -> AppSettings {
        try lock.withLock {
            guard let settings = try store.read(AppSettings.self, from: files.settings, report: noticeFor(.settings)) else {
                return AppSettings()
            }
            remembered.settings = settings
            return settings
        }
    }

    /// Replaces the saved settings. A settings file that holds none of Cupo’s keys is another tool’s and is left alone.
    public func saveSettings(_ settings: AppSettings) throws {
        try lock.withLock {
            try store.refuseForeignObject(at: files.settings) { Self.holdsAnyKey($0, of: Self.settingsKeys) }
            try restoreMissingDocuments(except: .settings)
            try store.replace(settings, at: files.settings)
            remembered.settings = settings
        }
    }

    /// The saved token ledger, or `nil` when none was saved.
    public func loadTokenLedger() throws -> Data? {
        try lock.withLock {
            try store.readBytes(from: files.tokenLedger)
        }
    }

    /// Replaces the saved token ledger. Like every document it is owner-only, and it is never written into another tool’s folder.
    public func saveTokenLedger(_ data: Data) throws {
        try lock.withLock {
            try restoreMissingDocuments(except: .tokenLedger)
            try store.writeBytes(data, to: files.tokenLedger)
        }
    }

    /// The notification ledger, or an empty one when nothing was saved.
    public func loadNotificationLedger() throws -> NotificationLedger {
        try lock.withLock {
            guard let ledger = try store.read(NotificationLedger.self, from: files.notifications,
                                              report: noticeFor(.notificationHistory)) else {
                return NotificationLedger()
            }
            remembered.ledger = ledger
            return ledger
        }
    }

    /// Replaces the notification ledger.
    public func saveNotificationLedger(_ ledger: NotificationLedger) throws {
        try lock.withLock {
            try store.refuseForeignObject(at: files.notifications) { Self.holdsAnyKey($0, of: Self.ledgerKeys) }
            try restoreMissingDocuments(except: .notifications)
            try store.replace(ledger, at: files.notifications)
            remembered.ledger = ledger
        }
    }

    /// Returns each sentence about saved data left out while loading once, then forgets it.
    public func consumeLoadNotices() -> [String] {
        lock.withLock {
            let notices = pendingNotices
            pendingNotices = []
            return notices
        }
    }

    /// `defaultDirectory()` with its inputs passed in, so tests can pin the environment and the home folder.
    static func resolvedDefaultDirectory(environment: [String: String], homeDirectory: URL) -> URL {
        let override = (environment["CUPO_DATA_DIR"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !override.isEmpty else {
            return homeDirectory
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
                .appendingPathComponent("Cupo", isDirectory: true)
        }
        if override == "~" {
            return homeDirectory
        }
        if override.hasPrefix("~/") {
            return homeDirectory.appendingPathComponent(String(override.dropFirst(2)), isDirectory: true)
        }
        return URL(fileURLWithPath: override, isDirectory: true)
    }

    /// `true` when `folder` is the home folder of one of the agent tools, judged by path after resolving links.
    static func isToolHome(_ folder: URL, homeDirectory: URL) -> Bool {
        let target = canonicalPath(folder)
        return toolHomeNames.contains { canonicalPath(homeDirectory.appendingPathComponent($0, isDirectory: true)) == target }
    }

    private static func canonicalPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// `true` when the object of a saved document has at least one of `keys`.
    private static func holdsAnyKey(_ document: JSONValue, of keys: Set<String>) -> Bool {
        guard let members = document.objectValue else { return false }
        return members.keys.contains { keys.contains($0) }
    }
    /// Runs before every write. A data folder that is gone is created again, and the other documents are then written back
    /// from memory, so that a removed folder does not lose the agents, the settings or the notification history. Whenever
    /// the folder was recreated, by this copy or by another, the folder lock is taken again first, so that a second copy
    /// cannot claim the folder while this one writes into it.
    func restoreMissingDocuments(except document: Document) throws {
        guard store.mayChangeFiles else { return }
        let missing = !FileManager.default.fileExists(atPath: directory.path)
        guard missing || folderLock?.isStale() == true else { return }
        if missing {
            try store.ensureDirectory(directory)
        }
        try retakeFolderLock()
        guard missing else { return }
        if document != .accounts, let accounts = remembered.accounts {
            try store.write(accounts, to: files.accounts)
        }
        if document != .settings, let settings = remembered.settings {
            try store.write(settings, to: files.settings)
        }
        if document != .notifications, let ledger = remembered.ledger {
            try store.write(ledger, to: files.notifications)
        }
    }

    /// Takes the folder lock again when the lock file on disk is no longer the one this copy holds, without creating the
    /// folder. Used before a change to an existing file, where a folder that is gone has nothing left to change.
    func ensureFolderLockHeld() throws {
        guard folderLock?.isStale() == true else { return }
        try retakeFolderLock()
    }

    /// Takes the folder lock again, for the folder as it is now. A copy that finds the lock held by another copy throws,
    /// so that it writes nothing into a folder the other copy is using.
    private func retakeFolderLock() throws {
        guard folderLock != nil else { return }
        switch FolderLock.acquire(in: directory) {
        case .acquired(let claim):
            folderLock = claim
        case .heldElsewhere:
            throw PersistenceError.heldElsewhere
        case .unavailable:
            break
        }
    }

    /// The handler a read reports to. It queues one notice for the document the first time entries are left out or the file is moved aside.
    func noticeFor(_ document: NoticeDocument) -> (ReadReport) -> Void {
        { [self] report in
            self.note(report, for: document)
        }
    }

    private func note(_ report: ReadReport, for document: NoticeDocument) {
        guard report.quarantined || report.skippedEntries > 0,
              noticedDocuments.insert(document.key).inserted else {
            return
        }
        if report.quarantined {
            pendingNotices.append(document.movedSentence)
        } else if let sentence = document.skippedSentence(report.skippedEntries, keptCopy: report.keptCopy) {
            pendingNotices.append(sentence)
        }
    }

    /// The documents a write may have to restore from memory.
    enum Document {
        case accounts, settings, notifications, snapshots, history, tokenLedger
    }

    /// The documents a load notice can concern.
    enum NoticeDocument {
        case agents
        case usageReadings
        case usageHistory(UUID)
        case settings
        case notificationHistory

        var key: String {
            switch self {
            case .agents: return "accounts"
            case .usageReadings: return "snapshots"
            case .usageHistory(let accountID): return "history|\(accountID.uuidString)"
            case .settings: return "settings"
            case .notificationHistory: return "notifications"
            }
        }

        var movedSentence: String {
            switch self {
            case .agents: return LoadNotice.sentence(moved: .agents)
            case .usageReadings: return LoadNotice.sentence(moved: .usageReadings)
            case .usageHistory: return LoadNotice.sentence(moved: .usageHistory)
            case .settings: return LoadNotice.sentence(moved: .settings)
            case .notificationHistory: return LoadNotice.sentence(moved: .notificationHistory)
            }
        }

        /// The sentence for entries left out of a list or map. `nil` for a single document, which has no entries.
        func skippedSentence(_ count: Int, keptCopy: Bool) -> String? {
            switch self {
            case .agents: return LoadNotice.sentence(skipped: .agents(count: count), keptCopy: keptCopy)
            case .usageReadings: return LoadNotice.sentence(skipped: .usageReadings(count: count), keptCopy: keptCopy)
            case .usageHistory: return LoadNotice.sentence(skipped: .usageSamples(count: count), keptCopy: keptCopy)
            case .settings, .notificationHistory: return nil
            }
        }
    }

    /// The documents as this storage last read or wrote them.
    private struct RememberedDocuments {
        var accounts: [AgentAccount]?
        var settings: AppSettings?
        var ledger: NotificationLedger?
    }
}
