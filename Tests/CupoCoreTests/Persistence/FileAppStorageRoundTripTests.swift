import Foundation
import Testing
@testable import CupoCore

@Suite struct FileAppStorageRoundTripTests {
    @Test func firstLaunchReturnsDefaultsAndCreatesNothing() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let accounts = try storage.loadAccounts()
            #expect(accounts == nil)
            let snapshots = try storage.loadSnapshots()
            #expect(snapshots.isEmpty)
            let settings = try storage.loadSettings()
            #expect(settings == AppSettings())
            let history = try storage.loadHistory(accountID: PersistenceFixtures.accountA)
            #expect(history.isEmpty)
            let ledger = try storage.loadNotificationLedger()
            #expect(ledger == NotificationLedger())
            #expect(!FileManager.default.fileExists(atPath: PersistenceFixtures.dataFolder(in: root).path))
        }
    }

    @Test func accountsSurviveARoundTrip() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let accounts = PersistenceFixtures.accounts()
            try storage.saveAccounts(accounts)
            let loaded = try storage.loadAccounts()
            #expect(loaded == accounts)
        }
    }

    @Test func aSavedEmptyAccountListIsNotMistakenForFirstLaunch() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            try storage.saveAccounts([])
            let loaded = try storage.loadAccounts()
            #expect(loaded != nil)
            #expect(loaded?.isEmpty == true)
        }
    }

    @Test func snapshotsSurviveARoundTripForEveryStatusAndSource() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let snapshots = PersistenceFixtures.snapshots()
            try storage.saveSnapshots(snapshots)
            let loaded = try storage.loadSnapshots()
            #expect(loaded == snapshots)
            #expect(loaded[PersistenceFixtures.accountA]?.status == .ok)
            #expect(loaded[PersistenceFixtures.accountB]?.status
                == .needsAuthentication("Sign in again to refresh this agent."))
            #expect(loaded[PersistenceFixtures.accountC]?.status
                == .unavailable("The account has no quota to report."))
            #expect(loaded[PersistenceFixtures.accountD]?.status == .failed("The request timed out."))
            #expect(loaded[PersistenceFixtures.accountD]?.source == .manual)
            #expect(loaded[PersistenceFixtures.accountE]?.source == .demo)
        }
    }

    @Test func windowsKeepEveryOptionalFieldWhetherSetOrUnset() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let set = PersistenceFixtures.fullWindow()
            let unset = PersistenceFixtures.bareWindow()
            let snapshot = UsageSnapshot(accountID: PersistenceFixtures.accountA, fetchedAt: PersistenceFixtures.now,
                                         status: .ok, source: .liveAPI, windows: [set, unset])
            try storage.saveSnapshots([PersistenceFixtures.accountA: snapshot])

            let loaded = try storage.loadSnapshots()
            let restored = try #require(loaded[PersistenceFixtures.accountA])
            let windows = restored.windows
            #expect(windows == [set, unset])
            #expect(windows[0].group == "Gemini Models")
            #expect(windows[0].resetsAt == set.resetsAt)
            #expect(windows[0].duration == 18_000)
            #expect(windows[0].isDisabled)
            #expect(windows[0].note == "Starts with your next message")
            #expect(windows[1].group == nil)
            #expect(windows[1].resetsAt == nil)
            #expect(windows[1].duration == nil)
            #expect(windows[1].note == nil)
        }
    }

    @Test func secondsSince1970DatesRoundTripExactlyIncludingSubSecondParts() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let instant = Date(timeIntervalSince1970: 1_791_734_000.123456789)
            let account = AgentAccount(id: PersistenceFixtures.accountA, name: "Precise", provider: .codex,
                                       createdAt: instant)
            try storage.saveAccounts([account])
            let loaded = try storage.loadAccounts()
            let restored = try #require(loaded?.first)
            #expect(restored.createdAt == instant)
        }
    }

    /// Documents the precision limit of `secondsSince1970`. A `Date` built by reference-date arithmetic can carry
    /// one bit that the 1970-based form cannot hold: the seconds value survives exactly, while the date itself moves
    /// by less than a microsecond.
    @Test func arbitraryDatesKeepTheirSecondsSince1970AndStayWithinAMicrosecond() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let instant = Date(timeIntervalSinceReferenceDate: 813_426_800.126543211)
            let account = AgentAccount(id: PersistenceFixtures.accountA, name: "Arbitrary", provider: .codex,
                                       createdAt: instant)
            try storage.saveAccounts([account])
            let loaded = try storage.loadAccounts()
            let restored = try #require(loaded?.first?.createdAt)
            #expect(restored.timeIntervalSince1970 == instant.timeIntervalSince1970)
            let drift = abs(restored.timeIntervalSinceReferenceDate - instant.timeIntervalSinceReferenceDate)
            #expect(drift < 0.000_001)
        }
    }

    @Test func settingsSurviveARoundTrip() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let settings = PersistenceFixtures.customizedSettings()
            try storage.saveSettings(settings)
            let loaded = try storage.loadSettings()
            #expect(loaded == settings)
        }
    }

    @Test func notificationLedgerSurvivesARoundTrip() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let ledger = PersistenceFixtures.ledger()
            try storage.saveNotificationLedger(ledger)
            let loaded = try storage.loadNotificationLedger()
            #expect(loaded == ledger)
        }
    }

    @Test func historySurvivesARoundTripWithSubSecondDates() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let points = PersistenceFixtures.history()
            try storage.appendHistory(points, accountID: PersistenceFixtures.accountA)
            let loaded = try storage.loadHistory(accountID: PersistenceFixtures.accountA)
            #expect(loaded == points)
        }
    }

    @Test func nonFiniteNumbersDoNotStopTheDocumentFromBeingSaved() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let odd = QuotaWindow(id: "odd", kind: .custom, title: "Odd", usedFraction: 0.2, duration: Double.infinity)
            let snapshot = UsageSnapshot(accountID: PersistenceFixtures.accountA, fetchedAt: PersistenceFixtures.now,
                                         status: .ok, source: .liveAPI, windows: [odd])
            try storage.saveSnapshots([PersistenceFixtures.accountA: snapshot])
            let loaded = try storage.loadSnapshots()
            #expect(loaded[PersistenceFixtures.accountA] == snapshot)
        }
    }

    @Test(arguments: [Double.infinity, -Double.infinity, Double.nan])
    func nonFiniteDurationsSurviveARoundTrip(_ value: Double) async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let window = QuotaWindow(id: "odd", kind: .custom, title: "Odd", usedFraction: 0.2, duration: value)
            let snapshot = UsageSnapshot(accountID: PersistenceFixtures.accountA, fetchedAt: PersistenceFixtures.now,
                                         status: .ok, source: .liveAPI, windows: [window])
            try storage.saveSnapshots([PersistenceFixtures.accountA: snapshot])
            let loaded = try storage.loadSnapshots()
            let restored = try #require(loaded[PersistenceFixtures.accountA]?.windows.first?.duration)
            if value.isNaN {
                #expect(restored.isNaN)
            } else {
                #expect(restored == value)
            }
        }
    }

    @Test func aNewStorageOnTheSameFolderReadsWhatWasSaved() async throws {
        try await PersistenceFixtures.withFolder { root in
            let folder = PersistenceFixtures.dataFolder(in: root)
            let first = FileAppStorage(directory: folder, now: { PersistenceFixtures.now })
            let accounts = PersistenceFixtures.accounts()
            let settings = PersistenceFixtures.customizedSettings()
            try first.saveAccounts(accounts)
            try first.saveSettings(settings)
            try first.appendHistory(PersistenceFixtures.history(), accountID: PersistenceFixtures.accountA)

            let relaunched = FileAppStorage(directory: folder, now: { PersistenceFixtures.now })
            let loadedAccounts = try relaunched.loadAccounts()
            #expect(loadedAccounts == accounts)
            let loadedSettings = try relaunched.loadSettings()
            #expect(loadedSettings == settings)
            let loadedHistory = try relaunched.loadHistory(accountID: PersistenceFixtures.accountA)
            #expect(loadedHistory == PersistenceFixtures.history())
        }
    }

    @Test func savingReplacesTheEarlierDocumentInsteadOfMergingIntoIt() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            try storage.saveSnapshots(PersistenceFixtures.snapshots())
            let only = try #require(PersistenceFixtures.snapshots()[PersistenceFixtures.accountA])
            try storage.saveSnapshots([PersistenceFixtures.accountA: only])
            let loadedSnapshots = try storage.loadSnapshots()
            #expect(loadedSnapshots == [PersistenceFixtures.accountA: only])

            let accounts = PersistenceFixtures.accounts()
            try storage.saveAccounts(accounts)
            try storage.saveAccounts([accounts[1]])
            let loadedAccounts = try storage.loadAccounts()
            #expect(loadedAccounts == [accounts[1]])
        }
    }
}
