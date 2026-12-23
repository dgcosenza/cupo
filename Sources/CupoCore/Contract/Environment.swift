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
    /// Parses delta-seconds only; use `retryAfter(relativeTo:)` to also honour an HTTP-date value.
    public var retryAfter: TimeInterval? {
        guard let raw = headers["retry-after"] else { return nil }
        return HTTPResponse.sanitizedRetryAfter(HTTPResponse.deltaSeconds(fromRetryAfter: raw))
    }

    /// Seconds until the provider should be retried, from a `Retry-After` header. Handles both a delay in
    /// seconds and an HTTP-date (IMF-fixdate, RFC 850, or asctime). The date is interpreted relative to
    /// `now`; a date at or before `now` yields zero. Non-finite, negative, and absurdly long values are ignored.
    public func retryAfter(relativeTo now: Date) -> TimeInterval? {
        guard let raw = headers["retry-after"] else { return nil }
        if let delta = HTTPResponse.sanitizedRetryAfter(HTTPResponse.deltaSeconds(fromRetryAfter: raw)) {
            return delta
        }
        guard let date = HTTPResponse.date(fromRetryAfter: raw) else { return nil }
        return HTTPResponse.sanitizedRetryAfter(max(0, date.timeIntervalSince(now)))
    }

    /// The longest delay Cupo honours from a provider: one week.
    public static let maximumRetryAfter: TimeInterval = 7 * 24 * 3600

    /// `seconds` when it is finite and within `0...maximumRetryAfter`, otherwise `nil`.
    public static func sanitizedRetryAfter(_ seconds: TimeInterval?) -> TimeInterval? {
        guard let seconds, seconds.isFinite, seconds >= 0, seconds <= maximumRetryAfter else { return nil }
        return seconds
    }

    /// Parses a `Retry-After` value as delta-seconds. Returns `nil` when the value is not a number.
    static func deltaSeconds(fromRetryAfter raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let seconds = TimeInterval(trimmed) else { return nil }
        return seconds
    }

    /// Parses a `Retry-After` value as an HTTP-date. Tries IMF-fixdate, obsolete RFC 850, and asctime.
    static func date(fromRetryAfter raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let date = parseIMFFixdate(trimmed) { return date }
        for formatter in retryAfterDateFormatters {
            if let date = formatter.date(from: trimmed) { return date }
        }
        if trimmed.hasSuffix(" GMT") {
            let normalized = String(trimmed.dropLast(4)) + " +0000"
            if let date = retryAfterGMTNormalizedFormatter.date(from: normalized) { return date }
        }
        return nil
    }

    /// Manual IMF-fixdate parser: `Sun, 06 Nov 1994 08:49:37 GMT`.
    private static func parseIMFFixdate(_ raw: String) -> Date? {
        // "Sun, 06 Nov 1994 08:49:37 GMT" -> ["Sun,", "06", "Nov", "1994", "08:49:37"]
        guard raw.hasSuffix(" GMT") else { return nil }
        let parts = raw.dropLast(4).split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 5 else { return nil }
        guard let day = Int(parts[1]), let year = Int(parts[3]) else { return nil }
        let months = ["Jan": 1, "Feb": 2, "Mar": 3, "Apr": 4, "May": 5, "Jun": 6,
                      "Jul": 7, "Aug": 8, "Sep": 9, "Oct": 10, "Nov": 11, "Dec": 12]
        guard let month = months[String(parts[2])] else { return nil }
        let timeParts = parts[4].split(separator: ":")
        guard timeParts.count == 3,
              let hour = Int(timeParts[0]), let minute = Int(timeParts[1]), let second = Int(timeParts[2]) else { return nil }
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        components.isLeapMonth = false
        guard let date = components.date else { return nil }
        return date
    }

    private static let retryAfterGMTNormalizedFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        formatter.isLenient = true
        return formatter
    }()

    private static let retryAfterDateFormatters: [DateFormatter] = {
        let locale = Locale(identifier: "en_US_POSIX")
        let timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",  // IMF-fixdate
            "EEE, dd MMM yyyy HH:mm:ss z",    // IMF-fixdate single-z
            "EEE, dd MMM yyyy HH:mm:ss Z",    // numeric zone
            "EEE, dd MMM yyyy HH:mm:ss 'GMT'", // IMF-fixdate literal GMT
            "EEEE, dd-MMM-yy HH:mm:ss zzz",   // obsolete RFC 850
            "EEEE, dd-MMM-yy HH:mm:ss z",
            "EEE MMM d HH:mm:ss yyyy",        // asctime
        ]
        return formats.map { format in
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.dateFormat = format
            formatter.isLenient = true
            return formatter
        }
    }()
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
    /// Returns a value in `0..<1` for jitter and other randomized decisions. Tests inject a deterministic value.
    public var randomUnit: @Sendable () -> Double
    /// Process environment variables visible to providers (such as `XDG_CONFIG_HOME` or `MUSE_TOKEN`).
    /// Tests pass explicit values so nothing reads the host process environment implicitly.
    public var environmentVariables: [String: String]

    public init(
        http: any HTTPClient,
        files: any FileAccess,
        keychain: any KeychainAccess,
        processes: any ProcessRunner,
        homeDirectory: URL,
        now: @escaping @Sendable () -> Date = { Date() },
        userAgent: String = ProviderEnvironment.defaultUserAgent,
        randomUnit: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        environmentVariables: [String: String] = [:]
    ) {
        self.http = http
        self.files = files
        self.keychain = keychain
        self.processes = processes
        self.homeDirectory = homeDirectory
        self.now = now
        self.userAgent = userAgent
        self.randomUnit = randomUnit
        self.environmentVariables = environmentVariables
    }

    /// Trimmed non-empty value of `name` from `environmentVariables`, or `nil` when absent or blank.
    public func environmentVariable(_ name: String) -> String? {
        guard let raw = environmentVariables[name] else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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
