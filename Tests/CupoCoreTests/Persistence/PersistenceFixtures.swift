import Foundation
import Testing
@testable import CupoCore

/// Fixed clock, fake sample data and file helpers shared by the persistence suites.
enum PersistenceFixtures {
    /// A fixed instant with a fractional second, so sub-second precision is exercised.
    static let now = Date(timeIntervalSince1970: 1_791_734_000.25)
    /// `now` in whole Unix seconds, as it appears in quarantine file names.
    static let nowUnixSeconds = 1_791_734_000

    static let accountA = UUID(uuidString: "6F1C2B3A-1111-4000-8000-00000000000A")!
    static let accountB = UUID(uuidString: "6F1C2B3A-1111-4000-8000-00000000000B")!
    static let accountC = UUID(uuidString: "6F1C2B3A-1111-4000-8000-00000000000C")!
    static let accountD = UUID(uuidString: "6F1C2B3A-1111-4000-8000-00000000000D")!
    static let accountE = UUID(uuidString: "6F1C2B3A-1111-4000-8000-00000000000E")!
    static let manualWindowID = UUID(uuidString: "6F1C2B3A-2222-4000-8000-000000000001")!

    /// The documents that live directly in the storage folder.
    enum Document: CaseIterable, Sendable {
        case accounts, snapshots, settings, notifications

        /// The file name the document is stored under.
        var fileName: String {
            switch self {
            case .accounts: return "accounts.json"
            case .snapshots: return "snapshots.json"
            case .settings: return "settings.json"
            case .notifications: return "notifications.json"
            }
        }
    }

    /// Unreadable contents a document might be found with. `wrongShape` is valid JSON whose top level is neither a list,
    /// nor an object, so no entry of it can be read at all. A list whose entries are wrong is a different case: its
    /// entries are skipped one by one.
    enum CorruptPayload: CaseIterable, Sendable {
        case binaryGarbage, truncatedJSON, emptyFile, wrongShape

        var data: Data {
            switch self {
            case .binaryGarbage: return Data([0x00, 0x9C, 0xFF, 0x42, 0x0A, 0x7F])
            case .truncatedJSON: return Data("{\"refreshIntervalSeconds\": 60,".utf8)
            case .emptyFile: return Data()
            case .wrongShape: return Data("42".utf8)
            }
        }
    }

    /// The folder a storage writes into: `<root>/data`, which does not exist until the first save.
    static func dataFolder(in root: URL) -> URL {
        root.appendingPathComponent("data", isDirectory: true)
    }

    /// A storage in `<root>/data` whose clock is pinned to `now`.
    static func storage(in root: URL) -> FileAppStorage {
        FileAppStorage(directory: dataFolder(in: root), now: { PersistenceFixtures.now })
    }

    /// The history file of `accountID` inside `<root>/data`: one JSON object per line.
    static func historyFile(for accountID: UUID, in root: URL) -> URL {
        dataFolder(in: root)
            .appendingPathComponent("history", isDirectory: true)
            .appendingPathComponent("\(accountID.uuidString).jsonl")
    }

    /// The history file of `accountID` in the earlier single-array format, which is migrated into `historyFile`.
    static func legacyHistoryFile(for accountID: UUID, in root: URL) -> URL {
        dataFolder(in: root)
            .appendingPathComponent("history", isDirectory: true)
            .appendingPathComponent("\(accountID.uuidString).json")
    }

    /// Runs `body` with a fresh folder under the system temporary directory and removes it afterwards.
    static func withFolder<T>(_ body: (URL) async throws -> T) async throws -> T {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-persistence-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try await body(folder)
    }

    /// Writes `data` to `url`, creating the folders above it.
    static func plant(_ data: Data, at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    /// The POSIX permission bits of `url`, such as `0o600`.
    static func mode(of url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let value = try #require(attributes[.posixPermissions] as? NSNumber)
        return value.intValue & 0o777
    }

    /// Sets the POSIX permission bits of `url`, such as `0o500`.
    static func setMode(_ mode: Int, of url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: mode)], ofItemAtPath: url.path)
    }

    /// The names of the direct children of `folder`, sorted.
    static func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    /// The quarantined copies of `name` in `folder`, sorted by name.
    static func quarantined(named name: String, in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("\(name).corrupt-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// A window with every optional field set.
    static func fullWindow() -> QuotaWindow {
        QuotaWindow(id: "gemini-5h", kind: .fiveHour, title: "5-hour window", group: "Gemini Models",
                    usedFraction: 0.42, resetsAt: now.addingTimeInterval(4 * 3600 + 300.125),
                    duration: 18_000, isDisabled: true, note: "Starts with your next message")
    }

    /// A window with every optional field unset.
    static func bareWindow() -> QuotaWindow {
        QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.61)
    }

    static func manualWindow() -> ManualWindow {
        ManualWindow(id: manualWindowID, title: "Monthly credits", kind: .monthly, periodSeconds: 2_592_000,
                     anchor: now.addingTimeInterval(-86_400.5), usedPercent: 33.5,
                     usedUpdatedAt: now.addingTimeInterval(-3_600))
    }

    static func accounts() -> [AgentAccount] {
        [
            AgentAccount(id: accountA, name: "Work Codex", provider: .codex, symbolName: "terminal",
                         tintHex: "#10A37F", isEnabled: true, notes: "Shared plan",
                         settings: [ProviderSettingKey.homePath: "~/.codex-work"],
                         createdAt: now.addingTimeInterval(-86_400), sortIndex: 0),
            AgentAccount(id: accountB, name: "Custom meter", provider: .manual, isEnabled: false,
                         manualWindows: [manualWindow()], createdAt: now.addingTimeInterval(-3_600.5),
                         sortIndex: 1),
        ]
    }

    /// One snapshot for each status and a spread of sources, so every case of both enums is written and read back.
    static func snapshots() -> [UUID: UsageSnapshot] {
        [
            accountA: UsageSnapshot(accountID: accountA, fetchedAt: now,
                                    lastSuccessAt: now.addingTimeInterval(-60),
                                    dataAsOf: now.addingTimeInterval(-120.75), status: .ok, source: .liveAPI,
                                    planName: "Plus", accountLabel: "tester@example.com",
                                    windows: [fullWindow(), bareWindow()],
                                    facts: [UsageFact(label: "Reset credits", value: "2 available")]),
            accountB: UsageSnapshot(accountID: accountB, fetchedAt: now,
                                    lastSuccessAt: now.addingTimeInterval(-900),
                                    status: .needsAuthentication("Sign in again to refresh this agent."),
                                    source: .localCache, windows: [bareWindow()]),
            accountC: UsageSnapshot(accountID: accountC, fetchedAt: now,
                                    status: .unavailable("The account has no quota to report."),
                                    source: .cliBridge),
            accountD: UsageSnapshot(accountID: accountD, fetchedAt: now,
                                    status: .failed("The request timed out."), source: .manual),
            accountE: UsageSnapshot(accountID: accountE, fetchedAt: now, status: .ok, source: .demo),
        ]
    }

    /// Settings with every value moved away from its default.
    static func customizedSettings() -> AppSettings {
        var settings = AppSettings()
        settings.refreshIntervalSeconds = 900
        settings.displayMode = .used
        settings.menuBarStyle = .pinnedAccount
        settings.menuBarAccountID = accountA
        settings.notificationsEnabled = false
        settings.warningThresholds = [50, 75, 90]
        settings.notifyOnReset = false
        settings.hideAccountLabels = false
        settings.showDockIcon = false
        settings.launchAtLogin = true
        settings.hasCompletedOnboarding = true
        return settings
    }

    /// Three history points, oldest first. The last one carries a sub-second fraction that is built
    /// from seconds since 1970, so it sits exactly on the grid that the stored form can hold.
    static func history() -> [HistoryPoint] {
        [
            HistoryPoint(windowID: "five_hour", timestamp: now.addingTimeInterval(-600), usedFraction: 0.1,
                         resetsAt: now.addingTimeInterval(3_600)),
            HistoryPoint(windowID: "weekly", timestamp: now.addingTimeInterval(-300.5), usedFraction: 0.42),
            HistoryPoint(windowID: "weekly", timestamp: Date(timeIntervalSince1970: 1_791_734_000.123456789),
                         usedFraction: 0.43),
        ]
    }

    static func ledger() -> NotificationLedger {
        NotificationLedger(delivered: [
            "threshold|\(accountA.uuidString)|five_hour|80|1791733980": now.addingTimeInterval(-900),
            "reset|\(accountA.uuidString)|weekly|none": now,
        ])
    }
}
