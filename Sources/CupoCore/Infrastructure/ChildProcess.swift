import Foundation

/// What a child process produced once it finished.
struct ChildResult: Sendable {
    var exitStatus: Int32
    var stdout: Data
    var stderr: Data
}

/// One launched child process, started in a process group of its own with its standard streams wired to Cupo.
///
/// Every helper the tool starts stays in that group, so a timeout or a cancellation signals all of them.
/// The exit is observed without reaping: the child stays a zombie, which keeps its id and its group reserved,
/// until `reap` collects the status. The group is therefore never signalled after its id could be reused.
/// The parent closes its copies of the child’s pipe ends as soon as the child has been spawned, otherwise end-of-file
/// would never reach the readers. Invariant: the exit bookkeeping (`isReaped`, `isTerminating`, `exitStatus`, `exitObserver`) is guarded by `lock`; readers and writer guard their own state.
final class ChildProcess: @unchecked Sendable {
    /// How long output may keep arriving after the child exited. Covers grandchildren that inherited the pipes.
    static let drainGrace: TimeInterval = 1
    /// How long the child gets after SIGTERM, and again after SIGKILL, before Cupo moves on.
    static let terminateGrace: TimeInterval = 2

    let toolName: String
    let stdin: StdinWriter?
    let stdout: PipeReader
    let stderr: PipeReader

    private let lock = NSLock()
    private let pid: pid_t
    /// Resolves once the child has exited. It is still a zombie at that point.
    private let exited = CompletionGate<Void>()
    /// Resolves once `terminate` has finished, which is after it has reaped the child or handed the reap to the background.
    private let terminated = CompletionGate<Void>()
    private var isReaped = false
    /// Set when `terminate` starts. From then on only `terminate` reaps the child, after it has signalled the group.
    private var isTerminating = false
    private var exitStatus: Int32 = 0
    private var exitObserver: DispatchSourceProcess?

    private init(toolName: String, pid: pid_t, stdin: StdinWriter?, stdout: PipeReader, stderr: PipeReader) {
        self.toolName = toolName
        self.pid = pid
        self.stdin = stdin
        self.stdout = stdout
        self.stderr = stderr
    }

    /// Starts `executable` in a new process group. Stdout and stderr are drained at once; stdout bytes also go to `onStdout`.
    /// `openStdin` adds a writable stdin pipe, otherwise stdin is `/dev/null`. With a `confinement` the command runs under
    /// its sandbox profile; `home` is the folder whose symbolic links the profile reads. `toolName` stays the original tool.
    /// Throws `ProviderError.notInstalled` when the process cannot be started.
    static func launch(
        executable: URL,
        arguments: [String],
        openStdin: Bool,
        collectLimit: Int,
        confinement: HelperConfinement?,
        home: URL,
        onStdout: @escaping @Sendable (Data) -> Void
    ) throws -> ChildProcess {
        let name = executable.lastPathComponent
        let command = confinement?.command(executable: executable, arguments: arguments, home: home)
            ?? (executable: executable, arguments: arguments)
        let pipes = try makePipes(count: openStdin ? 3 : 2, toolName: name)
        let outputPipe = pipes[0]
        let errorPipe = pipes[1]
        let inputPipe = openStdin ? pipes[2] : nil

        let stdout = PipeReader(fileDescriptor: outputPipe.read, collectLimit: collectLimit, onChunk: onStdout)
        let stderr = PipeReader(fileDescriptor: errorPipe.read, collectLimit: collectLimit, onChunk: { _ in })
        let stdin = inputPipe.map { StdinWriter(fileDescriptor: $0.write) }

        guard let pid = spawn(executable: command.executable, arguments: command.arguments, input: inputPipe?.read,
                              output: outputPipe.write, error: errorPipe.write) else {
            closeChildEnds(output: outputPipe, error: errorPipe, input: inputPipe)
            stdin?.close()
            stdout.forceEnd()
            stderr.forceEnd()
            throw ProviderError.notInstalled(String(localized: "\(name) is not installed or could not be started."))
        }
        closeChildEnds(output: outputPipe, error: errorPipe, input: inputPipe)
        let child = ChildProcess(toolName: name, pid: pid, stdin: stdin, stdout: stdout, stderr: stderr)
        child.observeExit()
        return child
    }

    /// Waits for the exit and for both output pipes to end, then returns what was collected.
    /// Stdin must already be queued to close, which `LiveProcessRunner.run` does before calling this.
    func finish() async -> ChildResult {
        await exited.wait()
        await stdout.waitForEnd()
        await stderr.waitForEnd()
        await stdin?.waitClosed()
        // A termination that has started reaps the child itself, once it has signalled the group. Wait for it, so that
        // the child is never reaped before its group has been signalled.
        if deferToTermination() {
            await terminated.wait()
        }
        let status = reap()
        return ChildResult(exitStatus: status, stdout: stdout.output(), stderr: stderr.output())
    }

    /// The child’s result, or `nil` once `timeout` elapsed. The timeout is decided by the timer before anything else,
    /// so a child that dies because of it is never reported as a normal exit. The child and its group have been
    /// signalled and reaped when this returns.
    func result(timeout: TimeInterval) async -> ChildResult? {
        let outcome = CompletionGate<ChildResult?>()
        Task {
            outcome.resolve(await self.finish())
        }
        let timer = Task {
            do {
                try await Task.sleep(for: .seconds(timeout))
            } catch {
                return
            }
            outcome.resolve(nil)
        }
        let value = await outcome.wait()
        timer.cancel()
        if value == nil {
            await terminate()
        }
        return value
    }

    /// Sends SIGTERM to the child’s process group, then SIGKILL to the whole group after `terminateGrace`.
    /// Helpers that ignored SIGTERM are killed too. The child is reaped before this returns, unless it survives
    /// SIGKILL; then it is reaped in the background once it exits.
    func terminate() async {
        defer { terminated.resolve(()) }
        markTerminating()
        signalGroup(SIGTERM)
        _ = await awaitExit(within: Self.terminateGrace)
        signalGroup(SIGKILL)
        if await awaitExit(within: Self.terminateGrace) {
            reap()
        } else {
            Task.detached { [self] in
                await self.exited.wait()
                self.reap()
            }
        }
    }

    /// Starts `terminate` without waiting. Used from cancellation handlers, which cannot await.
    func terminateInBackground() {
        Task.detached {
            await self.terminate()
        }
    }

    /// Waits, for at most `drainGrace`, until both output pipes have ended, then closes whatever is still open.
    /// A grandchild that left the process group can hold a pipe open forever; this keeps the wait bounded.
    func closeOutput() async {
        let ended = CompletionGate<Void>()
        let waiter = Task {
            await self.stdout.waitForEnd()
            await self.stderr.waitForEnd()
            ended.resolve(())
        }
        let timer = Task {
            do {
                try await Task.sleep(for: .seconds(Self.drainGrace))
            } catch {
                return
            }
            ended.resolve(())
        }
        await ended.wait()
        timer.cancel()
        stdout.forceEnd()
        stderr.forceEnd()
        await waiter.value
    }

    /// Sends `signal` to the child’s process group. Nothing is sent once the child is reaped, because its group id may then be reused.
    /// The check and the signal run under `lock`, so they cannot interleave with `reap`.
    private func signalGroup(_ signal: Int32) {
        lock.lock()
        defer { lock.unlock() }
        guard !isReaped else { return }
        _ = killpg(pid, signal)
    }

    /// Waits until the child exits or `seconds` pass, and returns `true` when it exited. The wait is not cut short when the
    /// caller is cancelled: a termination must see the exit before it reaps the child, or the caller would return while the
    /// child is still a zombie. The timer runs in a task of its own for the same reason.
    private func awaitExit(within seconds: TimeInterval) async -> Bool {
        let outcome = CompletionGate<Bool>()
        let timer = Task {
            do {
                try await Task.sleep(for: .seconds(seconds))
            } catch {
                return
            }
            outcome.resolve(false)
        }
        Task {
            await self.exited.wait()
            timer.cancel()
            outcome.resolve(true)
        }
        return await outcome.wait()
    }

    /// Records the exit and starts the drain grace period for the pipes. The child stays a zombie until `reap`.
    private func didExit() {
        exited.resolve(())
        let readers = [stdout, stderr]
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.drainGrace) {
            readers.forEach { $0.forceEnd() }
        }
    }

    private func markTerminating() {
        lock.lock()
        isTerminating = true
        lock.unlock()
    }

    /// Reaps the child now, unless a termination has started. Returns `true` when that termination will reap it.
    /// The check and the reap run under one lock, so `terminate` can never miss a reaped child’s group.
    private func deferToTermination() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if isTerminating {
            return true
        }
        reapLocked()
        return false
    }

    /// Collects the child’s status, once. Only called after the exit has been observed, so the wait does not block.
    @discardableResult
    private func reap() -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        reapLocked()
        return exitStatus
    }

    /// The reap itself. The caller holds `lock`.
    private func reapLocked() {
        guard !isReaped else { return }
        var raw: Int32 = 0
        while waitpid(pid, &raw, 0) == -1 && errno == EINTR {}
        isReaped = true
        exitObserver?.cancel()
        exitObserver = nil
        // A normal exit carries its code in the second byte; a signal death carries the signal number in the low bits.
        let signal = raw & 0x7f
        exitStatus = signal == 0 ? (raw >> 8) & 0xff : signal
    }

    /// Watches the child for its exit without reaping it.
    private func observeExit() {
        let observer = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit,
                                                        queue: DispatchQueue.global(qos: .utility))
        observer.setEventHandler { [weak self] in
            self?.didExit()
        }
        lock.lock()
        exitObserver = observer
        lock.unlock()
        observer.resume()
    }

    /// Starts the child with `posix_spawn` in a new process group, with the given descriptors as its standard streams.
    /// Returns the child’s process id, or `nil` when it cannot be started.
    private static func spawn(executable: URL, arguments: [String], input: Int32?, output: Int32, error: Int32) -> pid_t? {
        // The spawn types are opaque pointers: `init` allocates the object that the variable then refers to.
        var actions: posix_spawn_file_actions_t? = nil
        guard posix_spawn_file_actions_init(&actions) == 0 else { return nil }
        defer { posix_spawn_file_actions_destroy(&actions) }
        if let input {
            _ = posix_spawn_file_actions_adddup2(&actions, input, 0)
        } else {
            _ = posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        }
        _ = posix_spawn_file_actions_adddup2(&actions, output, 1)
        _ = posix_spawn_file_actions_adddup2(&actions, error, 2)
        // Every child starts in `/`, whatever directory the app was started from, so no tool holds a working directory in
        // the user’s folders. This is the macOS 26 name of the call; the `_np` variant is deprecated in that SDK.
        guard posix_spawn_file_actions_addchdir(&actions, "/") == 0 else { return nil }

        var attributes: posix_spawnattr_t? = nil
        guard posix_spawnattr_init(&attributes) == 0 else { return nil }
        defer { posix_spawnattr_destroy(&attributes) }
        // The child leads a group of its own, so a signal to the group reaches everything the tool starts.
        _ = posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP))
        _ = posix_spawnattr_setpgroup(&attributes, 0)

        let argv = CStringArray([executable.path] + arguments)
        let envp = CStringArray(childEnvironment().map { "\($0.key)=\($0.value)" }.sorted())
        var pid: pid_t = 0
        let status = posix_spawn(&pid, executable.path, &actions, &attributes, argv.pointers, envp.pointers)
        return status == 0 ? pid : nil
    }

    /// Creates pipes with close-on-exec set, so a child started later cannot inherit an unrelated pipe end.
    private static func makePipes(count: Int, toolName: String) throws -> [(read: Int32, write: Int32)] {
        var pipes: [(read: Int32, write: Int32)] = []
        for _ in 0..<count {
            var descriptors: [Int32] = [-1, -1]
            guard pipe(&descriptors) == 0 else {
                for created in pipes {
                    close(created.read)
                    close(created.write)
                }
                throw ProviderError.notInstalled(String(localized: "\(toolName) could not be started."))
            }
            for descriptor in descriptors {
                _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
            }
            pipes.append((read: descriptors[0], write: descriptors[1]))
        }
        return pipes
    }

    /// Closes the parent’s copies of the ends the child now owns, and the parent’s read end of stdin.
    private static func closeChildEnds(
        output: (read: Int32, write: Int32),
        error: (read: Int32, write: Int32),
        input: (read: Int32, write: Int32)?
    ) {
        close(output.write)
        close(error.write)
        if let input {
            close(input.read)
        }
    }

    private static func childEnvironment() -> [String: String] {
        childEnvironment(inheriting: ProcessInfo.processInfo.environment,
                         home: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// The only variables inherited from the app are these. Everything else in the app’s environment is dropped: a token
    /// that happens to be exported in the parent, or a loader hook such as `DYLD_INSERT_LIBRARIES`, must never reach a
    /// helper. `CODEX_HOME` is deliberately absent: the Codex CLI chooses its profile from it, so an inherited value would
    /// let the default profile’s run answer for another profile. A second profile sets its own home on its command line.
    private static let allowedInheritedVariables: Set<String> = [
        "HOME",            // The user's home directory, used by many CLIs for default config locations.
        "USER",            // The current user name, used by some tools for identity and cache paths.
        "LOGNAME",         // The login name, equivalent to USER on macOS.
        "SHELL",           // The user's shell, consulted by some CLIs when spawning subprocesses.
        "TMPDIR",          // The temporary directory, required for safe temp file creation.
        "LANG",            // The default locale, used for message and character encoding.
        "LC_ALL",          // The locale override, takes precedence over other LC_* and LANG.
        "PATH",            // The executable search path, rebuilt below with ToolSearchPath.
        "HTTP_PROXY",      // Uppercase HTTP proxy for CLIs that honour it.
        "http_proxy",      // Lowercase HTTP proxy for CLIs that honour it.
        "HTTPS_PROXY",     // Uppercase HTTPS proxy for CLIs that honour it.
        "https_proxy",     // Lowercase HTTPS proxy for CLIs that honour it.
        "NO_PROXY",        // Uppercase proxy bypass list.
        "no_proxy",        // Lowercase proxy bypass list.
        "ALL_PROXY",       // Uppercase fallback proxy for all protocols.
        "all_proxy",       // Lowercase fallback proxy for all protocols.
        "SSL_CERT_FILE",   // Custom CA bundle file for TLS verification.
        "SSL_CERT_DIR",    // Custom CA certificate directory for TLS verification.
        "NODE_EXTRA_CA_CERTS", // Extra CA certificates for Node-based CLIs.
        "XDG_CONFIG_HOME", // XDG config base directory used by CLIs that follow XDG conventions.
        "XDG_DATA_HOME",   // XDG data base directory.
        "XDG_CACHE_HOME",  // XDG cache base directory.
        "XDG_STATE_HOME",  // XDG state base directory.
        "CLAUDE_CONFIG_DIR", // Claude CLI config directory override.
    ]

    /// The environment of a child started from an app whose environment is `inherited`: only the allow-list above, LC_*
    /// locale variables, the rebuilt tool search path and plain output. `TERM` is not inherited (NO_COLOR stays forced).
    /// Children start in `/`, so `PWD` is `/` and no `OLDPWD` is passed on.
    static func childEnvironment(inheriting inherited: [String: String], home: URL) -> [String: String] {
        var environment: [String: String] = [:]
        for key in allowedInheritedVariables {
            if let value = inherited[key] { environment[key] = value }
        }
        for (key, value) in inherited where key.hasPrefix("LC_") {
            environment[key] = value
        }
        environment["PWD"] = "/"
        environment["PATH"] = ToolSearchPath.childPATH(home: home, existing: inherited["PATH"])
        environment["NO_COLOR"] = "1"
        environment["TERM"] = "dumb"
        return environment
    }
}

/// NUL-terminated copies of strings in the shape `posix_spawn` takes: a null-terminated array of pointers.
/// The copies are freed when the value goes out of scope, which is after the spawn call that uses them.
private final class CStringArray {
    let pointers: [UnsafeMutablePointer<CChar>?]

    init(_ strings: [String]) {
        pointers = strings.map { strdup($0) } + [nil]
    }

    deinit {
        for pointer in pointers {
            free(pointer)
        }
    }
}
