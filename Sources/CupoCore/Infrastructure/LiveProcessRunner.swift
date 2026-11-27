import Foundation

/// `ProcessRunner` that starts real processes.
///
/// Each output stream keeps at most 8 MB; the rest is read and discarded, so a chatty child never blocks.
/// A child is terminated on timeout and on task cancellation, and it has exited before `run` or `converse` returns.
/// Every child runs confined by `HelperConfinement`, so it cannot open the user’s personal folders.
public struct LiveProcessRunner: ProcessRunner {
    /// Bytes kept from each output stream of one call.
    static let outputLimit = 8 * 1024 * 1024

    /// The confinement of every child, or `nil` when children run unconfined (tests only).
    let confinement: HelperConfinement?
    /// The home folder that the confinement is made for. Its symbolic links are read when a command is confined.
    let home: URL

    /// Creates the runner for the app: children are confined away from the personal folders of the real home folder.
    public init() {
        self.init(home: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// Creates a runner whose children are confined for `home`, the folder the providers resolve `~` against.
    init(home: URL) {
        self.init(confinement: HelperConfinement.standard(home: home), home: home)
    }

    /// Creates a runner with an explicit confinement; `nil` runs children unconfined. `home` is the folder whose symbolic
    /// links the confinement reads. Tests pass a temporary folder, so that no test reads the real home folder.
    init(confinement: HelperConfinement?, home: URL) {
        self.confinement = confinement
        self.home = home
    }

    /// Finds a tool by name in the usual install directories. An absolute path is returned when it is executable.
    public func locate(_ tool: String) -> URL? {
        guard !tool.isEmpty else { return nil }
        let fileManager = FileManager.default
        if tool.hasPrefix("/") {
            let url = URL(fileURLWithPath: tool)
            return ToolSearchPath.isExecutableFile(url, fileManager: fileManager) ? url : nil
        }
        guard !tool.contains("/") else { return nil }
        let home = fileManager.homeDirectoryForCurrentUser
        for directory in ToolSearchPath.directories(home: home, fileManager: fileManager) {
            let candidate = directory.appendingPathComponent(tool)
            if ToolSearchPath.isExecutableFile(candidate, fileManager: fileManager) {
                return candidate
            }
        }
        return nil
    }

    /// Runs the tool to completion and returns its output, whatever its exit code.
    /// Throws `ProviderError.notInstalled` when it cannot start and `ProviderError.network` when `timeout` elapses.
    public func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        try Task.checkCancellation()
        let child = try ChildProcess.launch(
            executable: executable,
            arguments: arguments,
            openStdin: stdin != nil,
            collectLimit: Self.outputLimit,
            confinement: confinement,
            home: home,
            onStdout: { _ in }
        )
        if let stdin {
            child.stdin?.send(stdin)
        }
        child.stdin?.close()
        let result = await withTaskCancellationHandler {
            await child.result(timeout: timeout)
        } onCancel: {
            child.terminateInBackground()
        }
        try Task.checkCancellation()
        guard let result else {
            throw ProviderError.network(String(localized: "\(child.toolName) did not finish in time."))
        }
        return ProcessOutput(exitCode: result.exitStatus, stdout: result.stdout, stderr: result.stderr)
    }

    /// Writes each line to stdin and keeps stdin open. Returns the stdout lines read, up to and including the first
    /// line for which `isComplete` is `true`, or fewer when stdout closes, `timeout` passes or 8 MB of output has arrived.
    /// The child is closed and terminated before this returns.
    public func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        try Task.checkCancellation()
        let finished = CompletionGate<Void>()
        let splitter = LineSplitter(limit: Self.outputLimit, isComplete: isComplete) {
            finished.resolve(())
        }
        let child = try ChildProcess.launch(
            executable: executable,
            arguments: arguments,
            openStdin: true,
            collectLimit: 0,
            confinement: confinement,
            home: home,
            onStdout: { splitter.feed($0) }
        )
        child.stdin?.send(Data(stdinLines.map { $0 + "\n" }.joined().utf8))
        Task {
            await child.stdout.waitForEnd()
            finished.resolve(())
        }
        let timer = Task {
            do {
                try await Task.sleep(for: .seconds(timeout))
            } catch {
                return
            }
            finished.resolve(())
        }
        await withTaskCancellationHandler {
            await finished.wait()
        } onCancel: {
            child.terminateInBackground()
        }
        timer.cancel()
        // The child is signalled before its stdin closes, so that a child which answers end-of-file cannot print
        // once more before the signal reaches it.
        await child.terminate()
        child.stdin?.close()
        await child.stdin?.waitClosed()
        await child.closeOutput()
        splitter.finishInput()
        try Task.checkCancellation()
        return splitter.collectedLines()
    }
}
