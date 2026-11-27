import Foundation
@testable import CupoCore

/// The calendar, time zone and locale that presentation tests pin, so no expected text depends on the machine.
enum PinnedFormatting {
    static let locale = Locale(identifier: "en_GB")

    /// Buenos Aires time: UTC-3 all year round, so every expected clock time is stable.
    static let timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires") ?? .gmt

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        return calendar
    }()

    /// A moment in the pinned time zone, built from its calendar parts.
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        parts.second = second
        guard let date = calendar.date(from: parts) else {
            preconditionFailure("The test date \(year)-\(month)-\(day) does not exist.")
        }
        return date
    }
}

/// A `ProviderEnvironment` whose every capability refuses, for tests that need an environment but reach nothing.
enum PresentationTestEnvironment {
    static func make(now: Date) -> ProviderEnvironment {
        ProviderEnvironment(
            http: RefusingHTTPClient(),
            files: EmptyFileAccess(),
            keychain: EmptyKeychain(),
            processes: RefusingProcessRunner(),
            homeDirectory: URL(fileURLWithPath: "/Users/tester"),
            now: { now }
        )
    }
}

private struct RefusingHTTPClient: HTTPClient {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        throw ProviderError.network("No network access in presentation tests.")
    }
}

private struct EmptyFileAccess: FileAccess {
    func contents(of url: URL) throws -> Data {
        throw ProviderError.unavailable("No files are read in presentation tests.")
    }

    func fileExists(at url: URL) -> Bool { false }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        throw ProviderError.unavailable("No files are read in presentation tests.")
    }

    func modificationDate(of url: URL) -> Date? { nil }

    func resolvingSymlinks(in url: URL) -> URL { url }
}

private struct EmptyKeychain: KeychainAccess {
    func genericPassword(service: String, account: String?) async throws -> Data? { nil }
}

private struct RefusingProcessRunner: ProcessRunner {
    func locate(_ tool: String) -> URL? { nil }

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        throw ProviderError.notInstalled("No processes are run in presentation tests.")
    }

    func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        throw ProviderError.notInstalled("No processes are run in presentation tests.")
    }
}

/// Builders for the windows, accounts and snapshots that the presentation tests describe.
enum PresentationFixture {
    static func window(
        id: String = "five_hour",
        kind: WindowKind = .fiveHour,
        title: String = "5-hour window",
        group: String? = nil,
        used: Double,
        resetsAt: Date? = nil,
        duration: TimeInterval? = 18_000,
        disabled: Bool = false
    ) -> QuotaWindow {
        QuotaWindow(
            id: id,
            kind: kind,
            title: title,
            group: group,
            usedFraction: used,
            resetsAt: resetsAt,
            duration: duration,
            isDisabled: disabled
        )
    }

    static func account(_ id: String, _ name: String, _ provider: ProviderKind,
                        enabled: Bool = true, sortIndex: Int = 0) -> AgentAccount {
        guard let uuid = UUID(uuidString: id) else { preconditionFailure("Invalid test UUID \(id).") }
        return AgentAccount(id: uuid, name: name, provider: provider, isEnabled: enabled,
                            createdAt: Date(timeIntervalSince1970: 0), sortIndex: sortIndex)
    }

    static func snapshot(for account: AgentAccount, at now: Date, windows: [QuotaWindow],
                         status: SnapshotStatus = .ok) -> UsageSnapshot {
        UsageSnapshot(
            accountID: account.id,
            fetchedAt: now,
            lastSuccessAt: now,
            status: status,
            source: .demo,
            windows: windows
        )
    }
}
