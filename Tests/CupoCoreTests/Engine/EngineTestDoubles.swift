import Foundation
@testable import CupoCore

/// A clock the test moves by hand. The engine reads it only through `ProviderEnvironment.now`.
final class EngineClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) {
        current = start
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        current = current.addingTimeInterval(seconds)
    }
}

/// Fails every request. Engine tests never reach the network, so any call is a bug.
struct EngineNoHTTP: HTTPClient {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        throw ProviderError.network("Engine tests do not use the network.")
    }
}

/// An empty file system: nothing exists and nothing can be read.
struct EngineNoFiles: FileAccess {
    func contents(of url: URL) throws -> Data {
        throw CocoaError(.fileNoSuchFile)
    }

    func fileExists(at url: URL) -> Bool { false }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        throw CocoaError(.fileNoSuchFile)
    }

    func modificationDate(of url: URL) -> Date? { nil }

    func resolvingSymlinks(in url: URL) -> URL { url }
}

/// A keychain with no items.
struct EngineNoKeychain: KeychainAccess {
    func genericPassword(service: String, account: String?) async throws -> Data? { nil }
}

/// Finds no tools and runs nothing.
struct EngineNoProcesses: ProcessRunner {
    func locate(_ tool: String) -> URL? { nil }

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        throw ProviderError.notInstalled("Engine tests do not run processes.")
    }

    func converse(executable: URL, arguments: [String], stdinLines: [String], timeout: TimeInterval,
                  isComplete: @escaping @Sendable (String) -> Bool) async throws -> [String] {
        throw ProviderError.notInstalled("Engine tests do not run processes.")
    }
}

/// The environment every engine test uses. Its clock is the one the test holds.
func engineEnvironment(clock: EngineClock, randomUnit: @escaping @Sendable () -> Double = { 1 }) -> ProviderEnvironment {
    ProviderEnvironment(
        http: EngineNoHTTP(),
        files: EngineNoFiles(),
        keychain: EngineNoKeychain(),
        processes: EngineNoProcesses(),
        homeDirectory: URL(fileURLWithPath: "/Users/engine-tests"),
        now: { clock.now },
        randomUnit: randomUnit
    )
}

/// Checks `condition` on the main actor until it holds, yielding between the checks, and returns whether it held. The checks are
/// bounded, so a condition that never holds fails the test instead of hanging it. No fixed delay is assumed: a waiter only has
/// to reach the state within the bounded number of checks.
@MainActor
func pollUntil(_ condition: @MainActor () async -> Bool) async -> Bool {
    // A loaded Mac can delay a waiter for seconds, so the bound is generous: it is reached only when the condition never holds.
    for _ in 0..<5_000 {
        if await condition() {
            return true
        }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return await condition()
}

/// One scripted outcome of a fetch.
enum EngineStep: Sendable {
    case reading(ProviderReading)
    case failure(ProviderError)
    /// Throws an error that is not a `ProviderError`, which the engine must map to `invalidResponse`.
    case foreignError
    /// Throws `CancellationError`, as a cancelled task would.
    case cancelled
}

/// A non-`ProviderError` thrown by scripted providers.
struct EngineForeignError: Error {}

/// Serves scripted outcomes per account. While `holdFetches()` is active every fetch suspends until
/// `releaseHeldFetches()`, which lets a test control how many refreshes run at the same time.
actor EngineScript {
    private var queues: [UUID: [EngineStep]] = [:]
    private var calls: [UUID: Int] = [:]
    /// The ids of the fetches that have started, in the order they started.
    private(set) var startedIDs: [UUID] = []
    private var holding = false
    private var heldIDs: Set<UUID> = []
    private var held: [CheckedContinuation<Void, Never>] = []
    private var heldWaiters: [(count: Int, waiter: CheckedContinuation<Void, Never>)] = []
    private var inFlight = 0
    private(set) var peakInFlight = 0
    private var detectionsHeld = false
    private var heldDetections: [CheckedContinuation<Void, Never>] = []
    private var detectionWaiters: [CheckedContinuation<Void, Never>] = []
    /// How many fetches have returned, whatever they returned.
    private(set) var finishedCount = 0
    private var finishWaiters: [(count: Int, waiter: CheckedContinuation<Void, Never>)] = []

    /// Queues outcomes for the next fetches of `id`. When the queue is empty a fetch fails with "No scripted response."
    func queue(_ steps: [EngineStep], for id: UUID) {
        queues[id, default: []].append(contentsOf: steps)
    }

    /// How many fetches of `id` have started.
    func callCount(for id: UUID) -> Int {
        calls[id, default: 0]
    }

    /// Makes every fetch that starts from now on suspend until `releaseHeldFetches()`.
    func holdFetches() {
        holding = true
    }

    /// Makes every fetch of `id` that starts from now on suspend until `releaseHeldFetches()`.
    func holdFetches(for id: UUID) {
        heldIDs.insert(id)
    }

    /// How many fetches are suspended right now.
    var heldCount: Int {
        held.count
    }

    /// Returns once at least `count` fetches are suspended.
    func waitUntilHeld(_ count: Int) async {
        if held.count >= count { return }
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            heldWaiters.append((count: count, waiter: waiter))
        }
    }

    /// Returns once at least `count` fetches have returned, whatever they answered. A reply that arrives late is then
    /// known to have been processed, without a fixed sleep.
    func waitUntilFinished(_ count: Int) async {
        if finishedCount >= count { return }
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            finishWaiters.append((count: count, waiter: waiter))
        }
    }

    /// Lets the oldest suspended fetch continue and leaves the others suspended.
    func releaseOldestHeldFetch() {
        guard !held.isEmpty else { return }
        held.removeFirst().resume()
    }

    /// Stops holding new fetches and lets every suspended fetch continue.
    func releaseHeldFetches() {
        holding = false
        heldIDs.removeAll()
        let resumed = held
        held.removeAll()
        for continuation in resumed {
            continuation.resume()
        }
    }

    /// Makes every detection that starts from now on suspend until `releaseDetections()`.
    func holdDetections() {
        detectionsHeld = true
    }

    /// Lets every suspended detection continue and stops holding new ones.
    func releaseDetections() {
        detectionsHeld = false
        let resumed = heldDetections
        heldDetections.removeAll()
        for continuation in resumed {
            continuation.resume()
        }
    }

    /// Returns once at least one detection is suspended.
    func waitUntilDetectionHeld() async {
        if !heldDetections.isEmpty { return }
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            detectionWaiters.append(waiter)
        }
    }

    /// Called by the scripted providers before they answer a detection; suspends while detections are held.
    func passDetection() async {
        guard detectionsHeld else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            heldDetections.append(continuation)
            for waiter in detectionWaiters {
                waiter.resume()
            }
            detectionWaiters.removeAll()
        }
    }

    func respond(to account: AgentAccount) async throws -> ProviderReading {
        calls[account.id, default: 0] += 1
        startedIDs.append(account.id)
        inFlight += 1
        peakInFlight = max(peakInFlight, inFlight)
        defer {
            inFlight -= 1
            finishedCount += 1
            let ready = finishWaiters.filter { $0.count <= finishedCount }
            finishWaiters.removeAll { $0.count <= finishedCount }
            for entry in ready {
                entry.waiter.resume()
            }
        }
        if holding || heldIDs.contains(account.id) {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                held.append(continuation)
                let ready = heldWaiters.filter { $0.count <= held.count }
                heldWaiters.removeAll { $0.count <= held.count }
                for entry in ready {
                    entry.waiter.resume()
                }
            }
        }
        switch nextStep(for: account.id) {
        case .reading(let reading):
            return reading
        case .failure(let error):
            throw error
        case .foreignError:
            throw EngineForeignError()
        case .cancelled:
            throw CancellationError()
        }
    }

    private func nextStep(for id: UUID) -> EngineStep {
        guard var queue = queues[id], !queue.isEmpty else {
            return .failure(.unavailable("No scripted response."))
        }
        let step = queue.removeFirst()
        queues[id] = queue
        return step
    }
}

/// A provider whose fetches come from an `EngineScript`.
struct EngineScriptedProvider: UsageProvider {
    let kind: ProviderKind
    let script: EngineScript
    let detection: DetectionResult

    func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        await script.passDetection()
        return detection
    }

    func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        try await script.respond(to: account)
    }
}

/// The failure a `EngineFlakyStorage` throws while a failure is switched on.
struct EngineStorageFailure: Error {}

/// Wraps `InMemoryAppStorage` and throws on loads or saves when the test asks it to.
final class EngineFlakyStorage: AppStorage, @unchecked Sendable {
    let inner: InMemoryAppStorage
    private let lock = NSLock()
    private var failingLoads = false
    private var failingAccountLoads = false
    private var failingSaves = false
    private var pendingNotices: [String]
    private var historyNotices: [String] = []

    /// - Parameter notices: Load notices to return once from `consumeLoadNotices`, as a storage that left data out would.
    init(inner: InMemoryAppStorage, notices: [String] = []) {
        self.inner = inner
        pendingNotices = notices
    }

    func consumeLoadNotices() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        let notices = pendingNotices
        pendingNotices = []
        return notices
    }

    func setFailingLoads(_ value: Bool) {
        lock.lock()
        failingLoads = value
        lock.unlock()
    }

    func setFailingSaves(_ value: Bool) {
        lock.lock()
        failingSaves = value
        lock.unlock()
    }

    /// Makes the next history load report these notices, as a lazy compaction of a history file would.
    func setHistoryLoadNotices(_ notices: [String]) {
        lock.lock()
        historyNotices = notices
        lock.unlock()
    }

    private func checkLoad() throws {
        lock.lock()
        let failing = failingLoads
        lock.unlock()
        if failing { throw EngineStorageFailure() }
    }

    private func checkSave() throws {
        lock.lock()
        let failing = failingSaves
        lock.unlock()
        if failing { throw EngineStorageFailure() }
    }

    /// Makes only the load of the saved agents fail, so that the other stored state of a test still loads.
    func setFailingAccountLoads(_ value: Bool) {
        lock.lock()
        failingAccountLoads = value
        lock.unlock()
    }

    func loadAccounts() throws -> [AgentAccount]? {
        lock.lock()
        let failingAccounts = failingAccountLoads
        lock.unlock()
        if failingAccounts { throw EngineStorageFailure() }
        try checkLoad()
        return try inner.loadAccounts()
    }

    func saveAccounts(_ accounts: [AgentAccount]) throws {
        try checkSave()
        try inner.saveAccounts(accounts)
    }

    func loadSnapshots() throws -> [UUID: UsageSnapshot] {
        try checkLoad()
        return try inner.loadSnapshots()
    }

    func saveSnapshots(_ snapshots: [UUID: UsageSnapshot]) throws {
        try checkSave()
        try inner.saveSnapshots(snapshots)
    }

    func loadSettings() throws -> AppSettings {
        try checkLoad()
        return try inner.loadSettings()
    }

    func saveSettings(_ settings: AppSettings) throws {
        try checkSave()
        try inner.saveSettings(settings)
    }

    func loadHistory(accountID: UUID) throws -> [HistoryPoint] {
        try checkLoad()
        lock.lock()
        let notices = historyNotices
        historyNotices = []
        pendingNotices.append(contentsOf: notices)
        lock.unlock()
        return try inner.loadHistory(accountID: accountID)
    }

    func appendHistory(_ points: [HistoryPoint], accountID: UUID) throws {
        try checkSave()
        try inner.appendHistory(points, accountID: accountID)
    }

    func deleteHistory(accountID: UUID) throws {
        try checkSave()
        try inner.deleteHistory(accountID: accountID)
    }

    func loadNotificationLedger() throws -> NotificationLedger {
        try checkLoad()
        return try inner.loadNotificationLedger()
    }

    func saveNotificationLedger(_ ledger: NotificationLedger) throws {
        try checkSave()
        try inner.saveNotificationLedger(ledger)
    }
}
