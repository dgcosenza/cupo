import Foundation
import CupoTestSupport
@testable import CupoCore

/// Counts the bytes that `read(from:offset:maxLength:)` hands out, so a test can see whether a log was read once.
final class CountingFiles: FileAccess, @unchecked Sendable {
    let inner: InMemoryFileAccess
    private let lock = NSLock()
    private var bytes = 0

    init(_ inner: InMemoryFileAccess) {
        self.inner = inner
    }

    /// The bytes returned by every ranged read so far.
    var bytesRead: Int {
        lock.withLock { bytes }
    }

    func contents(of url: URL) throws -> Data { try inner.contents(of: url) }
    func fileExists(at url: URL) -> Bool { inner.fileExists(at: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try inner.contentsOfDirectory(at: url) }
    func modificationDate(of url: URL) -> Date? { inner.modificationDate(of: url) }
    func resolvingSymlinks(in url: URL) -> URL { inner.resolvingSymlinks(in: url) }
    func fileSize(of url: URL) -> UInt64? { inner.fileSize(of: url) }

    func read(from url: URL, offset: UInt64, maxLength: Int) throws -> Data {
        let data = try inner.read(from: url, offset: offset, maxLength: maxLength)
        lock.withLock { bytes += data.count }
        return data
    }
}

/// Reads samples from the line format of these tests: `t=<unix seconds> in=<n> out=<n> id=<text>`, with the optional fields
/// `cr=<n>` and `cw=<n>` for cache reads and cache writes. Every other line, and a line without a timestamp, carries no sample.
struct TestLogReader: TokenLogReader {
    let kind: ProviderKind = .claudeCode
    let files: [URL]

    func logFiles(for account: AgentAccount, modifiedSince since: Date, in environment: ProviderEnvironment) -> [URL] {
        files.filter { (environment.files.modificationDate(of: $0) ?? .distantPast) >= since }
    }

    func sample(fromLine line: String) -> TokenSample? {
        guard line.hasPrefix("t=") else { return nil }
        var timestamp: Double?
        var input = 0
        var output = 0
        var identifier: String?
        var cacheRead = 0
        var cacheWrite = 0
        for field in line.split(separator: " ") {
            let parts = field.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            switch parts[0] {
            case "t": timestamp = Double(parts[1])
            case "in": input = Int(parts[1]) ?? 0
            case "out": output = Int(parts[1]) ?? 0
            case "id": identifier = String(parts[1])
            case "cr": cacheRead = Int(parts[1]) ?? 0
            case "cw": cacheWrite = Int(parts[1]) ?? 0
            default: continue
            }
        }
        guard let timestamp else { return nil }
        return TokenSample(timestamp: Date(timeIntervalSince1970: timestamp),
                           tally: TokenTally(input: input, output: output, cacheRead: cacheRead, cacheWrite: cacheWrite),
                           id: identifier)
    }
}

/// The fakes for one ledger test: a file system, a clock the test moves, the environment over them and a storage that
/// counts the saves of the token ledger.
struct LedgerHarness {
    let files: InMemoryFileAccess
    let counting: CountingFiles
    let clock: TestClock
    let environment: ProviderEnvironment
    let storage: LedgerStorage

    init(clock start: Date) {
        files = InMemoryFileAccess()
        counting = CountingFiles(files)
        clock = TestClock(start)
        let clock = self.clock
        environment = ProviderEnvironment(
            http: FakeHTTPClient(), files: counting, keychain: FakeKeychain(), processes: FakeProcessRunner(),
            homeDirectory: TestEnvironment.home, now: { clock.now })
        storage = LedgerStorage()
    }
}

/// A storage that counts the saves of the token ledger and can refuse to load it.
final class LedgerStorage: AppStorage, @unchecked Sendable {
    let inner = InMemoryAppStorage()
    private let lock = NSLock()
    private var saves = 0
    private var refusesLoad = false

    /// How many times the ledger was saved.
    var ledgerSaves: Int {
        lock.withLock { saves }
    }

    /// Makes `loadTokenLedger` throw, as a ledger that exists but cannot be read would.
    func refuseLoadingLedger() {
        lock.withLock { refusesLoad = true }
    }

    func loadAccounts() throws -> [AgentAccount]? { try inner.loadAccounts() }
    func saveAccounts(_ accounts: [AgentAccount]) throws { try inner.saveAccounts(accounts) }
    func loadSnapshots() throws -> [UUID: UsageSnapshot] { try inner.loadSnapshots() }
    func saveSnapshots(_ snapshots: [UUID: UsageSnapshot]) throws { try inner.saveSnapshots(snapshots) }
    func loadSettings() throws -> AppSettings { try inner.loadSettings() }
    func saveSettings(_ settings: AppSettings) throws { try inner.saveSettings(settings) }
    func loadHistory(accountID: UUID) throws -> [HistoryPoint] { try inner.loadHistory(accountID: accountID) }
    func appendHistory(_ points: [HistoryPoint], accountID: UUID) throws { try inner.appendHistory(points, accountID: accountID) }
    func deleteHistory(accountID: UUID) throws { try inner.deleteHistory(accountID: accountID) }
    func loadNotificationLedger() throws -> NotificationLedger { try inner.loadNotificationLedger() }
    func saveNotificationLedger(_ ledger: NotificationLedger) throws { try inner.saveNotificationLedger(ledger) }

    func loadTokenLedger() throws -> Data? {
        let refused = lock.withLock { refusesLoad }
        if refused { throw CocoaError(.fileReadNoPermission) }
        return try inner.loadTokenLedger()
    }

    func saveTokenLedger(_ data: Data) throws {
        lock.withLock { saves += 1 }
        try inner.saveTokenLedger(data)
    }
}

