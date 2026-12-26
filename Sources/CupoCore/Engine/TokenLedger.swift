import Foundation
import os

/// What a count of an account’s logs reported (E4.2).
public enum TokenCountResult: Sendable, Equatable {
    /// The tokens processed in each requested interval, in the order the intervals were given.
    case ready([TokenTally])
    /// The logs hold more new bytes than one call may read. A later call continues where this one stopped.
    case backlog
    /// No log file of the account could be read, so nothing can be counted.
    case unavailable
}

/// Counts the tokens that an agent’s local session logs record, incrementally.
///
/// The ledger keeps, for each log file, how far the file has been read, the tokens of each minute in it and the largest tally
/// of each recent request, so that a request a log writes on several lines is counted once. A call reads only the bytes that
/// arrived since the previous call, so a log is read once however often it is counted. All of the reading happens on this
/// actor, never on the main actor, and only the samples a reader returns leave the reader.
public actor TokenLedger {
    /// The bounds of one call. The defaults are the specified ones; tests lower them.
    struct Limits: Sendable {
        /// The new bytes one call may read. A backlog beyond it waits for a later call. The budget must exceed the longest line
        /// read: a call starts again at the last complete line, so a smaller budget would never complete that line.
        var readBudget = 256 << 20
        /// The bytes requested by one `FileAccess.read` call.
        var chunkSize = 1 << 20
        /// A line longer than this is skipped.
        var maximumLineBytes = 8 << 20
        /// The requests of each file that are remembered with their largest tally. A request forgotten beyond this limit counts
        /// in full again when one of its lines appears.
        var recentIdentifierLimit = 512
        /// Minutes and files that have not been listed for this long are dropped when the ledger is saved.
        var retention: TimeInterval = 35 * 24 * 3600
        /// A file’s listing time is refreshed at most this often, so that an unchanged ledger is not saved again.
        var listingPrecision: TimeInterval = 3600
    }

    private static let logger = Logger(subsystem: "net.fnxlabs.cupo", category: "token-ledger")

    /// The shortest time between two saves while the ledger keeps changing. A change waits in memory until then, unless a backlog
    /// completes, and `flush()` saves whatever is left when the app quits. A ledger that is lost only means that its logs are read
    /// again at the next launch.
    static let saveInterval: TimeInterval = 10 * 60

    private let storage: any AppStorage
    private let environment: ProviderEnvironment
    private let limits: Limits
    /// The ledger as the last call left it. `nil` until the first call loads it from storage.
    private var loadedLedger: TokenLedgerDocument?
    /// `false` when the saved ledger could not be read. It is then never written over, so its contents survive.
    private var mayPersist = true
    /// `true` while the ledger holds changes that are not saved yet.
    private var hasUnsavedChanges = false
    /// When the ledger was last saved, by the environment’s clock. `nil` until this run saves it.
    private var lastSavedAt: Date?
    /// The accounts whose last call reported a backlog, so that the call which ends one saves at once.
    private var backloggedAccounts: Set<UUID> = []

    /// A ledger that keeps its document in `storage` and reads the logs through `environment`.
    public init(storage: any AppStorage, environment: ProviderEnvironment) {
        self.init(storage: storage, environment: environment, limits: Limits())
    }

    init(storage: any AppStorage, environment: ProviderEnvironment, limits: Limits) {
        self.storage = storage
        self.environment = environment
        self.limits = limits
    }

    /// Brings the ledger up to date with the account’s logs, within one call’s read budget, and reports what the counts hold.
    /// A backlog is not an error: it means that a later call continues where this one stopped, and the caller decides whether to
    /// call again. The ledger is saved at most every `saveInterval` while it changes, and at once when a backlog completes.
    public func count(for account: AgentAccount, reader: any TokenLogReader,
                      intervals: [DateInterval]) async -> TokenCountResult {
        guard let earliest = intervals.map(\.start).min() else { return .ready([]) }
        var ledger = takeLoadedDocument()
        defer { loadedLedger = ledger }
        let now = environment.now()
        var budget = limits.readBudget
        var keys = Set<String>()
        var backlog = false
        var readable = 0
        var didChange = false
        for url in reader.logFiles(for: account, modifiedSince: earliest, in: environment) {
            guard keys.insert(url.path).inserted else { continue }
            switch advance(url, reader: reader, now: now, budget: &budget, ledger: &ledger, didChange: &didChange) {
            case .unreadable:
                continue
            case .complete:
                readable += 1
            case .pending:
                readable += 1
                backlog = true
            }
        }
        if didChange {
            hasUnsavedChanges = true
        }
        let completesBacklog = backloggedAccounts.contains(account.id) && !backlog
        if backlog {
            backloggedAccounts.insert(account.id)
        } else {
            backloggedAccounts.remove(account.id)
        }
        if completesBacklog || (hasUnsavedChanges && isSaveDue(at: now)) {
            save(&ledger, now: now)
        }
        if backlog {
            return .backlog
        }
        guard readable > 0 else { return .unavailable }
        return .ready(intervals.map { tally(of: $0, over: keys, in: ledger) })
    }

    /// The tokens processed in each interval, or `nil` while a backlog is still being read and when nothing can be read. It is
    /// `count(for:reader:intervals:)` for callers that do not continue a backlog.
    public func tallies(for account: AgentAccount, reader: any TokenLogReader,
                        intervals: [DateInterval]) async -> [TokenTally]? {
        guard case .ready(let tallies) = await count(for: account, reader: reader, intervals: intervals) else {
            return nil
        }
        return tallies
    }

    /// Saves the ledger if it holds changes that are not saved yet. The app calls it when it quits.
    public func flush() async {
        guard hasUnsavedChanges, var ledger = loadedLedger else { return }
        loadedLedger = nil
        defer { loadedLedger = ledger }
        save(&ledger, now: environment.now())
    }

    /// How far a call got with one log file.
    private enum Progress {
        /// The file could not be read, so the call counts without it.
        case unreadable
        /// Every byte the file had is in the ledger.
        case complete
        /// The read budget ran out first; a later call reads the rest.
        case pending
    }

    /// Reads the new bytes of one log file into the ledger, within `budget`, and reports how far it got.
    private func advance(_ url: URL, reader: any TokenLogReader, now: Date, budget: inout Int,
                         ledger: inout TokenLedgerDocument, didChange: inout Bool) -> Progress {
        let files = environment.files
        let key = url.path
        guard let size = files.fileSize(of: url) else { return .unreadable }
        let modified = files.modificationDate(of: url)
        let previous = ledger.files[key]
        var state: TokenLedgerFile
        if let known = previous, !isReplaced(known, size: size, modified: modified) {
            state = known
        } else {
            state = TokenLedgerFile(offset: 0, size: 0, modifiedAt: .distantPast, listedAt: .distantPast,
                                    skippingLine: false, recentRequests: [], buckets: [:])
        }
        if now.timeIntervalSince(state.listedAt) >= limits.listingPrecision {
            state.listedAt = now
        }
        state.size = size
        state.modifiedAt = modified ?? state.modifiedAt

        var scanner = LogLineScanner(offset: state.offset, skipping: state.skippingLine,
                                     maximumLineBytes: limits.maximumLineBytes)
        var requests = RecentRequests(state.recentRequests, limit: limits.recentIdentifierLimit)
        var progress = Progress.complete
        while scanner.nextOffset < size {
            guard budget > 0 else {
                progress = .pending
                break
            }
            let length = Int(min(UInt64(limits.chunkSize), UInt64(budget), size - scanner.nextOffset))
            // Each chunk is read and scanned inside its own autorelease pool. The file handle returns autoreleased
            // data, and without a pool every chunk of a call stays alive until the call ends. Measured on the owner’s
            // Mac while the first count read 2 GB of logs in bounded calls: the peak footprint was 2.1 GB without the
            // pool and 74 MB with it. No test can observe the pool, so the measurement is recorded here.
            let readable: Bool = autoreleasepool {
                guard let chunk = try? files.read(from: url, offset: scanner.nextOffset, maxLength: length),
                      !chunk.isEmpty else {
                    return false
                }
                budget -= chunk.count
                scanner.feed(chunk) { line in
                    record(line, reader: reader, state: &state, requests: &requests)
                }
                return true
            }
            guard readable else {
                progress = .unreadable
                break
            }
        }
        state.offset = scanner.committedOffset
        state.skippingLine = scanner.skipping
        state.recentRequests = requests.saved
        if state != previous {
            ledger.files[key] = state
            didChange = true
        }
        return progress
    }

    /// `true` when the file is smaller, or older, than it was when the ledger last read it: it was replaced, so it is read again.
    /// A file of exactly the same size with a newer modification date was rewritten rather than appended to, which is how a
    /// truncate-and-regrow rotation looks when it lands on the same length.
    private func isReplaced(_ known: TokenLedgerFile, size: UInt64, modified: Date?) -> Bool {
        let knownEnd = max(known.size, known.offset)
        if size < knownEnd {
            return true
        }
        if let modified, modified < known.modifiedAt {
            return true
        }
        if size == knownEnd, knownEnd > 0, let modified, modified > known.modifiedAt {
            return true
        }
        return false
    }

    /// Counts the sample of one complete line into `state`. A line without an identifier is always counted. The first line of a
    /// request is counted in full, in its own minute. A later line of a remembered request adds only what it raises the request’s
    /// largest tally by, to the minute of the request’s first line, so a request counts its component-wise maximum however the
    /// reads were split. A later line that raises nothing changes nothing.
    private func record(_ line: Data, reader: any TokenLogReader, state: inout TokenLedgerFile,
                        requests: inout RecentRequests) {
        let text = String(decoding: line, as: UTF8.self)
        guard let sample = reader.sample(fromLine: text), let minute = Self.minute(of: sample.timestamp) else {
            return
        }
        let tally = TokenLedgerDocument.bounded(sample.tally)
        guard let identifier = sample.id else {
            Self.add(tally, toMinute: minute, in: &state)
            return
        }
        guard let known = requests.request(identifier) else {
            requests.remember(TokenLedgerRequest(id: identifier, minute: minute, tally: tally))
            Self.add(tally, toMinute: minute, in: &state)
            return
        }
        let largest = TokenLedgerDocument.largest(known.tally, tally)
        guard largest != known.tally else { return }
        requests.update(identifier, tally: largest)
        Self.add(TokenLedgerDocument.excess(of: largest, over: known.tally), toMinute: known.minute, in: &state)
    }

    /// Adds `tally` to the bucket of `minute` in `state`.
    private static func add(_ tally: TokenTally, toMinute minute: Int64, in state: inout TokenLedgerFile) {
        state.buckets[minute] = TokenLedgerDocument.sum(state.buckets[minute] ?? .zero, tally)
    }

    /// The tokens of the minutes that lie in `interval`, summed over the listed files. A minute belongs to the interval when
    /// it starts at or after the interval’s start rounded down to the minute, and before the interval’s end.
    private func tally(of interval: DateInterval, over keys: Set<String>, in ledger: TokenLedgerDocument) -> TokenTally {
        let first = Self.minute(of: interval.start) ?? .min
        let end = interval.end.timeIntervalSince1970
        var total = TokenTally.zero
        for key in keys {
            guard let file = ledger.files[key] else { continue }
            for (minute, counts) in file.buckets where minute >= first && Double(minute) * 60 < end {
                total = TokenLedgerDocument.sum(total, counts)
            }
        }
        return total
    }

    /// `true` when the ledger may be saved at `now`: no save happened in this run yet, or the last one is `saveInterval` or more
    /// ago. A clock that went back counts as due, so that a clock set back does not stop the saves.
    private func isSaveDue(at now: Date) -> Bool {
        guard let lastSavedAt else { return true }
        let elapsed = now.timeIntervalSince(lastSavedAt)
        return elapsed < 0 || elapsed >= Self.saveInterval
    }

    /// Drops what is too old to be counted again, then writes the ledger. A failed write is logged, and the next call
    /// counts again from the same state. Nothing is written when the saved ledger could not be read, but its in-memory
    /// copy is still pruned so that a run that cannot save does not keep growing.
    private func save(_ ledger: inout TokenLedgerDocument, now: Date) {
        let cutoff = now.addingTimeInterval(-limits.retention)
        let oldest = Self.minute(of: cutoff) ?? .min
        ledger.files = ledger.files.filter { $0.value.listedAt >= cutoff }
        for key in Array(ledger.files.keys) {
            guard var file = ledger.files[key] else { continue }
            file.buckets = file.buckets.filter { $0.key >= oldest }
            ledger.files[key] = file
        }
        guard mayPersist else { return }
        do {
            try storage.saveTokenLedger(try ledger.encoded())
            lastSavedAt = now
            hasUnsavedChanges = false
        } catch {
            // Leave the save due: the next count tries again instead of waiting a whole save interval after a failed write.
            Self.logger.error("The token ledger could not be saved. The next count takes it again from the logs.")
        }
    }

    /// Takes ownership of the in-memory ledger so mutations happen in-place without triggering a Copy-On-Write clone of
    /// the entire dictionary. Callers restore `loadedLedger` via `defer`. On first use, loads the saved document from disk.
    private func takeLoadedDocument() -> TokenLedgerDocument {
        if let existing = loadedLedger {
            loadedLedger = nil
            return existing
        }
        var loaded = TokenLedgerDocument()
        do {
            if let data = try storage.loadTokenLedger() {
                if let decoded = TokenLedgerDocument.decode(data) {
                    loaded = decoded
                } else {
                    Self.logger.error("The saved token ledger could not be decoded and was discarded.")
                }
            }
        } catch {
            mayPersist = false
            Self.logger.error("The saved token ledger could not be read. It is not overwritten in this run.")
        }
        return loaded
    }

    /// The whole minute, counted from 1970, that holds `date`, or `nil` for a date that cannot be represented.
    private static func minute(of date: Date) -> Int64? {
        let minutes = (date.timeIntervalSince1970 / 60).rounded(.down)
        guard minutes.isFinite, abs(minutes) < 9.0e15 else { return nil }
        return Int64(minutes)
    }
}
