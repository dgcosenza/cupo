import Foundation
import Observation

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
    }

    private(set) var state: State = .idle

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
        }
    }

    /// Starts exactly `~/.local/bin/ai-rewire --home <home> --brain <home>/AI-Brain run`.
    public func start() {
        guard !isRunning else { return }
        guard isAvailable else {
            state = .failedToStart
            return
        }

        let home = self.home
        let outputProbe = AIRewireOutputProbe()
        let pipe = Pipe()
        let process = Process()
        process.executableURL = executable
        process.arguments = [
            "--home", home.path,
            "--brain", home.appendingPathComponent("AI-Brain", isDirectory: true).path,
            "run",
        ]
        process.currentDirectoryURL = home
        // Keep unrelated launchd credentials and developer environment variables out of the child.
        process.environment = [
            "HOME": home.path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8",
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe

        let reader = pipe.fileHandleForReading
        reader.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                try? handle.close()
                return
            }
            // Inspect only the fixed lock-conflict phrase. Other output may contain local history details, so it is
            // drained and discarded rather than shown in Cupo or written to a log.
            outputProbe.append(data)
        }
        process.terminationHandler = { [weak self] process in
            let exitCode = process.terminationStatus
            let lockConflict = outputProbe.foundActiveRun
            Task { @MainActor [weak self] in
                self?.finish(exitCode: exitCode, lockConflict: lockConflict)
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
            state = .failedToStart
        }
    }

    private func finish(exitCode: Int32, lockConflict: Bool) {
        process?.terminationHandler = nil
        process = nil
        output = nil
        if lockConflict {
            state = .alreadyRunning
        } else if exitCode == 0 {
            state = .completed(Date())
        } else {
            state = .failed(Date(), exitCode)
        }
    }
}

/// Streaming detector that retains no command output beyond the suffix needed to match one phrase.
/// Invariant: `suffix` and `didFindActiveRun` are guarded by `lock`; `phrase` is immutable.
private final class AIRewireOutputProbe: @unchecked Sendable {
    private let lock = NSLock()
    private let phrase = Data("another ai-rewire run is active".utf8)
    private var suffix = Data()
    private var didFindActiveRun = false

    var foundActiveRun: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didFindActiveRun
    }

    func append(_ bytes: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard !didFindActiveRun else { return }
        var window = suffix
        window.append(bytes)
        didFindActiveRun = window.range(of: phrase) != nil
        suffix = Data(window.suffix(max(phrase.count - 1, 0)))
    }
}
