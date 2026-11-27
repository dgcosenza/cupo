import Foundation

// CONTRACT FILE — shared by every target. Additive changes only.
//
// Providers never touch URLSession, FileManager, the keychain or Process
// directly. They go through `ProviderEnvironment`, so every provider can be
// unit-tested offline with the fakes in `CupoTestSupport`.

// MARK: - HTTP

public struct HTTPRequest: Sendable, Equatable {
    public var method: String
    public var url: URL
    public var headers: [String: String]
    public var body: Data?
    public var timeout: TimeInterval

    public init(
        method: String = "GET",
        url: URL,
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval = 20
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.timeout = timeout
    }
}

public struct HTTPResponse: Sendable, Equatable {
    public var status: Int
    /// Header names are lower-cased.
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public var isSuccess: Bool { (200..<300).contains(status) }

    /// Seconds from a `Retry-After` header, when present and a sensible number.
    /// Non-finite, negative and absurdly long values (`inf`, `nan`, more than a week) are ignored.
    public var retryAfter: TimeInterval? {
        guard let raw = headers["retry-after"], let seconds = TimeInterval(raw.trimmingCharacters(in: .whitespaces)) else {
            return nil
        }
        return HTTPResponse.sanitizedRetryAfter(seconds)
    }

    /// The longest delay Cupo honours from a provider: one week.
    public static let maximumRetryAfter: TimeInterval = 7 * 24 * 3600

    /// `seconds` when it is finite and within `0...maximumRetryAfter`, otherwise `nil`.
    public static func sanitizedRetryAfter(_ seconds: TimeInterval?) -> TimeInterval? {
        guard let seconds, seconds.isFinite, seconds >= 0, seconds <= maximumRetryAfter else { return nil }
        return seconds
    }
}

public protocol HTTPClient: Sendable {
    /// Performs the request. Returns the response for ANY HTTP status.
    /// Throws `ProviderError.network` only for transport failures (offline, timeout, TLS…).
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

// MARK: - Files

public protocol FileAccess: Sendable {
    /// Returns the file’s bytes. Throws if the file is missing or unreadable.
    func contents(of url: URL) throws -> Data
    func fileExists(at url: URL) -> Bool
    /// Direct children of a directory. Throws if it is missing or unreadable.
    func contentsOfDirectory(at url: URL) throws -> [URL]
    func modificationDate(of url: URL) -> Date?
    /// The URL with every symbolic link resolved.
    func resolvingSymlinks(in url: URL) -> URL
    /// The file's size in bytes, or `nil` when it does not exist.
    func fileSize(of url: URL) -> UInt64?
    /// Up to `maxLength` bytes starting at `offset`. Returns fewer bytes at the end of the file and
    /// empty data at or past it. Lets a caller follow a large, growing log without re-reading it.
    func read(from url: URL, offset: UInt64, maxLength: Int) throws -> Data
}

public extension FileAccess {
    // Defaults in terms of `contents(of:)`, so small in-memory implementations need nothing more.
    func fileSize(of url: URL) -> UInt64? {
        guard fileExists(at: url), let data = try? contents(of: url) else { return nil }
        return UInt64(data.count)
    }

    func read(from url: URL, offset: UInt64, maxLength: Int) throws -> Data {
        let data = try contents(of: url)
        guard maxLength > 0, offset < UInt64(data.count) else { return Data() }
        let start = Int(offset)
        let end = min(data.count, start + maxLength)
        return data.subdata(in: start..<end)
    }
}

// MARK: - Keychain

public protocol KeychainAccess: Sendable {
    /// The secret of a generic-password item, or `nil` when no such item exists.
    /// Throws `ProviderError.needsAuthentication` when the item exists but cannot be read.
    func genericPassword(service: String, account: String?) async throws -> Data?
}

// MARK: - Processes

public struct ProcessOutput: Sendable, Equatable {
    public var exitCode: Int32
    public var stdout: Data
    public var stderr: Data

    public init(exitCode: Int32, stdout: Data = Data(), stderr: Data = Data()) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public var stdoutString: String { String(decoding: stdout, as: UTF8.self) }
}

public protocol ProcessRunner: Sendable {
    /// Finds a command-line tool by name in the well-known install directories
    /// (Homebrew, ~/.local/bin, …). GUI apps do not inherit the shell’s PATH.
    func locate(_ tool: String) -> URL?

    /// Runs a tool to completion and returns its output. The child is killed
    /// and `ProviderError.network` is thrown when `timeout` elapses.
    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput

    /// Holds a line-oriented conversation with a long-lived tool: writes
    /// `stdinLines` (each followed by a newline), keeps stdin open, and collects
    /// stdout lines until `isComplete` returns `true` for a line or `timeout`
    /// elapses. The child is always terminated before returning.
    /// Returns every stdout line read, including the completing one.
    func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String]
}

// MARK: - Environment

/// Every side-effecting capability a provider may use.
public struct ProviderEnvironment: Sendable {
    public var http: any HTTPClient
    public var files: any FileAccess
    public var keychain: any KeychainAccess
    public var processes: any ProcessRunner
    /// The user’s home directory. Providers resolve `~` against this, never against `NSHomeDirectory()`.
    public var homeDirectory: URL
    public var now: @Sendable () -> Date
    /// Sent as `User-Agent` on every request. Cupo identifies itself honestly.
    public var userAgent: String

    public init(
        http: any HTTPClient,
        files: any FileAccess,
        keychain: any KeychainAccess,
        processes: any ProcessRunner,
        homeDirectory: URL,
        now: @escaping @Sendable () -> Date = { Date() },
        userAgent: String = ProviderEnvironment.defaultUserAgent
    ) {
        self.http = http
        self.files = files
        self.keychain = keychain
        self.processes = processes
        self.homeDirectory = homeDirectory
        self.now = now
        self.userAgent = userAgent
    }

    public static let defaultUserAgent = "Cupo/1.0 (macOS; personal usage monitor)"

    /// Expands a leading `~` against `homeDirectory` and returns a file URL.
    public func expandingTilde(_ path: String) -> URL {
        if path == "~" { return homeDirectory }
        if path.hasPrefix("~/") {
            return homeDirectory.appendingPathComponent(String(path.dropFirst(2)))
        }
        return URL(fileURLWithPath: path)
    }

    /// `homeDirectory` followed by the given path components.
    public func home(_ components: String...) -> URL {
        components.reduce(homeDirectory) { $0.appendingPathComponent($1) }
    }
}
