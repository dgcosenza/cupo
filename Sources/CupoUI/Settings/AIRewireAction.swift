import Foundation
import Observation
import CupoCore

/// Runs the owner's local AI-Rewire installation when explicitly requested from Cupo.
/// The executable and argument list are fixed; no shell, user-supplied command, or inherited credentials are used.
@MainActor @Observable
public final class AIRewireAction {
    enum State: Equatable {
        case idle
        case running
        case completed(Date)
        case alreadyRunning
        case failed(Date, Int32)
        case failedToStart
        case rejectedName
        case skillAlreadyStored
        case skillLocked
        case rejectedContent
    }

    private(set) var state: State = .idle
    /// Session count read from `~/AI-Brain/BRAIN.md` after a completed sync, when present.
    private(set) var lastSessionCount: Int?

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var output: Pipe?

    public init() {}

    private var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    private var executable: URL { home.appendingPathComponent(".local/bin/ai-rewire") }

    public var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: executable.path)
    }

    public var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    public var statusText: String {
        switch state {
        case .idle:
            return isAvailable
                ? String(localized: "Runs only when you start it here.")
                : String(localized: "AI-Rewire was not found in ~/.local/bin.")
        case .running:
            return String(localized: "Processing local AI history. This can take a few minutes.")
        case .completed(let date):
            return String(localized: "AI-Rewire finished at \(date.formatted(date: .omitted, time: .shortened)).")
        case .alreadyRunning:
            return String(localized: "AI-Rewire is already running. Try again after it finishes.")
        case .failed(let date, let code):
            return String(localized: "AI-Rewire failed with exit code \(code) at \(date.formatted(date: .omitted, time: .shortened)).")
        case .failedToStart:
            return String(localized: "Cupo could not start AI-Rewire.")
        case .rejectedName:
            return String(localized: "A skill name is lower-case words separated by single hyphens.")
        case .skillAlreadyStored:
            return String(localized: "That skill is already stored. Replace it to change it.")
        case .skillLocked:
            return String(localized: "That skill is locked. Unlock it before replacing or removing it.")
        case .rejectedContent:
            return String(localized: "AI-Rewire’s security guard rejected the text. Nothing was saved.")
        }
    }

    /// Starts exactly `~/.local/bin/ai-rewire --home <home> --brain <home>/AI-Brain run`.
    public func start() {
        perform(.run)
    }

    /// Stores the shared profile from the text the user edited. The file is removed after AI-Rewire reads it.
    public func storeProfile(_ text: String) {
        store(text, as: { .profile($0) })
    }

    /// Stores the operating memory from the text the user edited. The file is removed after AI-Rewire reads it.
    public func storeOperatingMemory(_ text: String) {
        store(text, as: { .operatingMemory($0) })
    }

    /// Adds a skill from a local markdown file the user chose. The file is not deleted.
    public func addSkill(file: URL) {
        perform(.addSkill(file))
    }

    /// Replaces the skill of the same name from a local markdown file the user chose. The file is not deleted.
    public func replaceSkill(file: URL) {
        perform(.replaceSkill(file))
    }

    /// Removes one skill by the name AI-Rewire stored. Other skills stay.
    public func removeSkill(named name: String) {
        perform(.removeSkill(name))
    }

    /// Locks one skill so replace and remove are refused until unlocked.
    public func lockSkill(named name: String) {
        perform(.lockSkill(name))
    }

    /// Unlocks one skill so replace and remove are allowed again.
    public func unlockSkill(named name: String) {
        perform(.unlockSkill(name))
    }

    private func store(_ text: String, as command: (URL) -> AIRewireCommand) {
        guard let url = writePrivateFile(text) else {
            state = .failedToStart
            return
        }
        perform(command(url), temporaryFile: url)
    }

    /// A mode-0600 file in the temporary directory. `nil` when it cannot be written.
    private func writePrivateFile(_ text: String) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-ai-rewire-\(UUID().uuidString).md")
        do {
            try SecureFileWrite.write(Data(text.utf8), to: url)
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    /// Runs `command`. `temporaryFile` is removed when the child finishes. Output is drained and not kept.
    func perform(_ command: AIRewireCommand, temporaryFile: URL? = nil) {
        guard !isRunning else {
            delete(temporaryFile)
            return
        }
        guard let arguments = command.arguments(home: home) else {
            delete(temporaryFile)
            state = .rejectedName
            return
        }
        guard isAvailable else {
            delete(temporaryFile)
            state = .failedToStart
            return
        }

        let home = self.home
        let outputProbe = AIRewireOutputProbe()
        let pipe = Pipe()
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = home
        // Keep unrelated launchd credentials and developer environment variables out of the child.
        process.environment = AIRewireCommand.childEnvironment(home: home)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe

        let reader = pipe.fileHandleForReading
        let pipeEnded = PipeDrainGate()
        reader.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                pipeEnded.resolve()
                return
            }
            // Inspect only the fixed lock-conflict and guard phrases. Other output may contain local history details,
            // so it is drained and discarded rather than shown in Cupo or written to a log.
            outputProbe.append(data)
        }
        process.terminationHandler = { [weak self] process in
            let exitCode = process.terminationStatus
            Task {
                // Wait briefly for readabilityHandler to observe EOF so fast-exiting errors are never missed.
                await pipeEnded.wait(upTo: .milliseconds(500))
                let lockConflict = outputProbe.foundActiveRun
                let alreadyStored = outputProbe.foundAlreadyExists
                let skillLocked = outputProbe.foundSkillLocked
                let securityRejected = outputProbe.foundSecurityRejected
                if let temporaryFile {
                    try? FileManager.default.removeItem(at: temporaryFile)
                }
                await MainActor.run { [weak self] in
                    guard let self else {
                        reader.readabilityHandler = nil
                        try? reader.close()
                        return
                    }
                    self.finish(
                        exitCode: exitCode,
                        lockConflict: lockConflict,
                        alreadyStored: alreadyStored,
                        skillLocked: skillLocked,
                        securityRejected: securityRejected
                    )
                }
            }
        }

        self.process = process
        self.output = pipe
        state = .running
        do {
            try process.run()
            // The child now owns its duplicated writer handle. Closing ours lets the reader observe EOF on exit.
            try? pipe.fileHandleForWriting.close()
        } catch {
            process.terminationHandler = nil
            reader.readabilityHandler = nil
            try? reader.close()
            try? pipe.fileHandleForWriting.close()
            self.process = nil
            self.output = nil
            delete(temporaryFile)
            state = .failedToStart
        }
    }

    private func finish(
        exitCode: Int32,
        lockConflict: Bool,
        alreadyStored: Bool,
        skillLocked: Bool,
        securityRejected: Bool
    ) {
        process?.terminationHandler = nil
        process = nil
        if let reader = output?.fileHandleForReading {
            reader.readabilityHandler = nil
            try? reader.close()
        }
        output = nil
        if lockConflict {
            state = .alreadyRunning
        } else if securityRejected && exitCode != 0 {
            state = .rejectedContent
        } else if skillLocked && exitCode != 0 {
            state = .skillLocked
        } else if alreadyStored && exitCode != 0 {
            state = .skillAlreadyStored
        } else if exitCode == 0 {
            let finishedAt = Date()
            state = .completed(finishedAt)
            refreshSessionCount()
        } else {
            state = .failed(Date(), exitCode)
        }
    }

    /// Reads the integer session count from `~/AI-Brain/BRAIN.md` off the main actor after a run completes.
    private func refreshSessionCount() {
        let brainURL = AIRewireFiles.brain(home: home).appendingPathComponent("BRAIN.md")
        Task.detached(priority: .utility) { [weak self] in
            let text = (try? Data(contentsOf: brainURL)).flatMap { String(data: $0, encoding: .utf8) }
            let count = text.flatMap(AIRewireFiles.sessionCount(inBrainMarkdown:))
            await MainActor.run { [weak self] in
                self?.lastSessionCount = count
            }
        }
    }

    private func delete(_ url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// One-shot gate resolved when the child's stdout/stderr pipe reaches EOF.
/// Invariant: `resolved` and `waiters` are accessed only under `lock`; continuations are resumed after unlocking.
private final class PipeDrainGate: @unchecked Sendable {
    private let lock = NSLock()
    private var resolved = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func resolve() {
        lock.lock()
        guard !resolved else {
            lock.unlock()
            return
        }
        resolved = true
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for waiter in pending {
            waiter.resume()
        }
    }

    func wait(upTo limit: Duration) async {
        let timer = Task {
            try? await Task.sleep(for: limit)
            self.resolve()
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if resolved {
                lock.unlock()
                continuation.resume()
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
        timer.cancel()
    }
}

/// Streaming detector that retains no command output beyond the suffix needed to match one phrase.
/// Invariant: `suffix` and the match flags are guarded by `lock`; the target phrases are immutable.
final class AIRewireOutputProbe: @unchecked Sendable {
    private let lock = NSLock()
    private let activeRun = Data("another ai-rewire run is active".utf8)
    private let alreadyExists = Data("already exists".utf8)
    private let skillLocked = Data("is locked".utf8)
    private let securityRejected = Data("rejected by security guard".utf8)
    private var suffix = Data()
    private var didFindActiveRun = false
    private var didFindAlreadyExists = false
    private var didFindSkillLocked = false
    private var didFindSecurityRejected = false

    var foundActiveRun: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didFindActiveRun
    }

    var foundAlreadyExists: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didFindAlreadyExists
    }

    var foundSkillLocked: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didFindSkillLocked
    }

    var foundSecurityRejected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didFindSecurityRejected
    }

    func append(_ bytes: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard !didFindActiveRun || !didFindAlreadyExists || !didFindSkillLocked || !didFindSecurityRejected else {
            return
        }
        var window = suffix
        window.reserveCapacity(suffix.count + bytes.count)
        for byte in bytes {
            window.append((byte >= 65 && byte <= 90) ? byte + 32 : byte)
        }
        if window.range(of: activeRun) != nil { didFindActiveRun = true }
        if window.range(of: alreadyExists) != nil { didFindAlreadyExists = true }
        if window.range(of: skillLocked) != nil { didFindSkillLocked = true }
        if window.range(of: securityRejected) != nil { didFindSecurityRejected = true }
        let keep = max(activeRun.count, alreadyExists.count, skillLocked.count, securityRejected.count) - 1
        suffix = Data(window.suffix(max(keep, 0)))
    }
}
