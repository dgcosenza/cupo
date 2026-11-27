import Foundation
import CupoCore

/// `ProcessRunner` that answers from registered handlers and records every invocation.
///
/// Handlers are matched on the executable’s last path component. An invocation that no handler matches
/// fails with `ProviderError.notInstalled`. The fake never waits: `timeout` is ignored, and a handler that
/// wants to simulate a timeout throws `ProviderError.network`. Every call is recorded, including calls that fail.
/// Invariant: the tool map, handlers and `recorded` are accessed only under `lock`; handlers run outside it.
public final class FakeProcessRunner: ProcessRunner, @unchecked Sendable {
    /// One recorded call: the executable, its arguments and the stdin lines it was given.
    public struct Invocation: Sendable, Equatable {
        /// The executable URL that was passed in.
        public var executable: URL
        /// The arguments that were passed in.
        public var arguments: [String]
        /// The stdin lines of a `converse` call, or the non-empty lines of the stdin data of a `run` call.
        public var stdinLines: [String]

        /// Creates a recorded call.
        public init(executable: URL, arguments: [String], stdinLines: [String]) {
            self.executable = executable
            self.arguments = arguments
            self.stdinLines = stdinLines
        }
    }

    /// Answers a `run` call from its arguments and stdin data.
    public typealias RunHandler = @Sendable ([String], Data?) throws -> ProcessOutput
    /// Answers a `converse` call from its arguments and stdin lines, with the lines the child would print.
    public typealias ConverseHandler = @Sendable ([String], [String]) throws -> [String]

    private let lock = NSLock()
    private var toolLocations: [String: URL] = [:]
    private var runHandlers: [String: RunHandler] = [:]
    private var converseHandlers: [String: ConverseHandler] = [:]
    private var recorded: [Invocation] = []

    /// Creates a runner with no tools and no handlers.
    public init() {}

    /// Makes `locate(name)` return `url`.
    public func setTool(_ name: String, at url: URL) {
        lock.withLock {
            toolLocations[name] = url
        }
    }

    /// Answers `run` calls of the tool named `name`.
    public func onRun(tool name: String, _ handler: @escaping @Sendable (_ arguments: [String], _ stdin: Data?) throws -> ProcessOutput) {
        lock.withLock {
            runHandlers[name] = handler
        }
    }

    /// Answers `converse` calls of the tool named `name` with the lines the child would print.
    public func onConverse(tool name: String, _ handler: @escaping @Sendable (_ arguments: [String], _ stdinLines: [String]) throws -> [String]) {
        lock.withLock {
            converseHandlers[name] = handler
        }
    }

    /// Every invocation so far, in order.
    public var invocations: [Invocation] {
        lock.withLock { recorded }
    }

    /// The URL registered with `setTool`, or `nil` for an unknown tool.
    public func locate(_ tool: String) -> URL? {
        lock.withLock { toolLocations[tool] }
    }

    /// Records the call, then answers it with the `run` handler of the executable’s name.
    public func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        let name = executable.lastPathComponent
        let handler: RunHandler? = lock.withLock {
            recorded.append(Invocation(executable: executable, arguments: arguments, stdinLines: Self.lines(of: stdin)))
            return runHandlers[name]
        }
        guard let handler else {
            throw ProviderError.notInstalled("\(name) is not installed.")
        }
        return try handler(arguments, stdin)
    }

    /// Records the call, then answers it with the `converse` handler. Like the live runner, returns nothing after the first completing line.
    public func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        let name = executable.lastPathComponent
        let handler: ConverseHandler? = lock.withLock {
            recorded.append(Invocation(executable: executable, arguments: arguments, stdinLines: stdinLines))
            return converseHandlers[name]
        }
        guard let handler else {
            throw ProviderError.notInstalled("\(name) is not installed.")
        }
        let lines = try handler(arguments, stdinLines)
        if let index = lines.firstIndex(where: isComplete) {
            return Array(lines[...index])
        }
        return lines
    }

    private static func lines(of stdin: Data?) -> [String] {
        guard let stdin else { return [] }
        return String(decoding: stdin, as: UTF8.self).split(separator: "\n").map(String.init)
    }
}
