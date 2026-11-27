import Foundation
import Testing
@testable import CupoCore

@Suite("Backup documents")
struct BackupDocumentTests {
    private let day = Date(timeIntervalSince1970: 1_791_734_000)

    private func account(_ name: String, id: UUID = UUID(), provider: ProviderKind = .codex) -> AgentAccount {
        AgentAccount(
            id: id,
            name: name,
            provider: provider,
            notes: "Work",
            settings: [ProviderSettingKey.homePath: "~/.codex-work"],
            manualWindows: [
                ManualWindow(title: "Weekly", kind: .weekly, periodSeconds: 604_800,
                             anchor: day, usedPercent: 40, usedUpdatedAt: day)
            ],
            createdAt: day
        )
    }

    private func settings() -> AppSettings {
        var settings = AppSettings()
        settings.appearance = .dark
        settings.displayMode = .used
        settings.refreshIntervalSeconds = 900
        settings.warningThresholds = [70, 90]
        return settings
    }

    @Test func aBackupRoundTripsEveryAgentAndSetting() throws {
        let accounts = [account("Codex Work", provider: .codex), account("Claude", provider: .claudeCode)]
        let data = try BackupDocument.encode(accounts: accounts, settings: settings(), exportedAt: day)
        let decoded = try BackupDocument.decode(data)

        #expect(decoded.format == CupoBackup.formatIdentifier)
        #expect(decoded.version == CupoBackup.currentVersion)
        #expect(decoded.exportedAt == day)
        #expect(decoded.accounts == accounts)
        #expect(decoded.settings == settings())
    }

    @Test func aForeignDocumentIsRefused() throws {
        let data = try JSONEncoder().encode(["hello": "world"])
        #expect(throws: BackupError.notACupoBackup) { try BackupDocument.decode(data) }
        #expect(throws: BackupError.notACupoBackup) { try BackupDocument.decode(Data("not json".utf8)) }
    }

    @Test func aDocumentWithAnotherMarkerIsRefused() throws {
        var backup = CupoBackup(accounts: [], settings: AppSettings(), exportedAt: day)
        backup.format = "another.tool"
        let data = try encoded(backup)
        #expect(throws: BackupError.notACupoBackup) { try BackupDocument.decode(data) }
    }

    @Test func aNewerVersionIsRefusedWithItsNumber() throws {
        var backup = CupoBackup(accounts: [], settings: AppSettings(), exportedAt: day)
        backup.version = CupoBackup.currentVersion + 1
        let data = try encoded(backup)
        #expect(throws: BackupError.unsupportedVersion(backup.version)) { try BackupDocument.decode(data) }
    }

    @Test func aNewerVersionIsRecognizedEvenWhenItsContentsCannotBeDecoded() throws {
        let data = Data(#"""
        {"format":"net.fnxlabs.cupo.backup","version":2,"exportedAt":"2026-10-19T12:00:00Z",
         "accounts":[{"id":"00000000-0000-4000-8000-000000000001","name":"Future","provider":"futureProvider"}],
         "settings":{"appearance":"sepia"}}
        """#.utf8)
        #expect(throws: BackupError.unsupportedVersion(2)) { try BackupDocument.decode(data) }
    }

    @Test func duplicateAgentIdentifiersAreRefused() throws {
        let id = UUID()
        let accounts = [account("One", id: id), account("Two", id: id)]
        let data = try BackupDocument.encode(accounts: accounts, settings: AppSettings(), exportedAt: day)
        #expect(throws: BackupError.duplicateAccountIDs) { try BackupDocument.decode(data) }
    }

    @Test func aFilePastTheLimitIsRefusedBeforeItIsParsed() {
        let data = Data(count: BackupDocument.maximumBytes + 1)
        #expect(throws: BackupError.tooLarge) { try BackupDocument.decode(data) }
    }

    @Test func theSuggestedNameCarriesTheExportDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 19, hour: 12))!
        #expect(BackupDocument.suggestedFilename(at: date, calendar: calendar) == "Cupo Backup 2026-10-19.json")
    }

    private func encoded(_ backup: CupoBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(backup)
    }
}
