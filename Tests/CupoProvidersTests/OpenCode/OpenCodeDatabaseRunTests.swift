import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The usage statement run by the system's sqlite3 against a real database that each test builds in a temporary folder.
/// These tests check the statement's filters, cut-offs and JSON paths with SQLite itself, not with a fake tool.
@Suite struct OpenCodeDatabaseRunTests {
    /// One row of OpenCode's `message` table: its creation time in Unix milliseconds and its JSON data.
    struct Row {
        let time: Int
        let data: String
    }

    /// One row of a current database's `session_message` table: its type, its creation time and its JSON data.
    struct SessionRow {
        let type: String
        let time: Int
        let data: String
    }

    /// Rows around the reference clock, Sunday 2026-10-11 15:53:20 UTC. The five-hour cut-off is 10:53:20 that day, midnight is
    /// 00:00, and the week began on Monday 2026-10-05 at 00:00 UTC. Each boundary has a row exactly on it and one a millisecond
    /// before it.
    static let boundaryRows: [Row] = [
        // Exactly at the five-hour cut-off: counted in every period. Its reasoning tokens are not counted.
        Row(time: 1_791_716_000_000, data: #"{"role":"assistant","cost":0.5,"tokens":{"input":100,"output":50,"reasoning":25,"cache":{"read":1000,"write":10}}}"#),
        // One millisecond before the cut-off: today and this week, not the last five hours.
        Row(time: 1_791_715_999_999, data: #"{"role":"assistant","cost":0.25,"tokens":{"input":200,"output":0,"reasoning":0,"cache":{"read":0,"write":0}}}"#),
        // Exactly at local midnight: today and this week.
        Row(time: 1_791_676_800_000, data: #"{"role":"assistant","cost":0.1,"tokens":{"input":300,"output":30,"reasoning":0,"cache":{"read":0,"write":0}}}"#),
        // One millisecond before midnight: this week only.
        Row(time: 1_791_676_799_999, data: #"{"role":"assistant","cost":0.2,"tokens":{"input":400,"output":40,"reasoning":0,"cache":{"read":0,"write":0}}}"#),
        // Exactly at the start of the week: this week only.
        Row(time: 1_791_158_400_000, data: #"{"role":"assistant","cost":1.0,"tokens":{"input":1000,"output":100,"reasoning":0,"cache":{"read":0,"write":0}}}"#),
        // One millisecond before the week: never counted.
        Row(time: 1_791_158_399_999, data: #"{"role":"assistant","cost":9.0,"tokens":{"input":999999,"output":0,"reasoning":0,"cache":{"read":0,"write":0}}}"#),
        // A user message carries no usage.
        Row(time: 1_791_734_000_000, data: #"{"role":"user","cost":0,"tokens":{"input":5000,"output":0,"reasoning":0,"cache":{"read":0,"write":0}}}"#),
        // Malformed JSON is left out, and it does not make the statement fail.
        Row(time: 1_791_734_000_000, data: "{\"role\":\"assistant\","),
    ]

    /// Rows of a current database: the fixture message of `deepseek-v4.1-flash-free`, a second row of the same model, a
    /// heavier row of another model, and a user row that carries no usage.
    static let sessionRows: [SessionRow] = [
        SessionRow(type: "assistant", time: 1_791_703_016_397, data: OpenCodeFixtures.sessionMessageData),
        SessionRow(type: "assistant", time: 1_791_703_016_397, data: #"{"model":{"id":"deepseek-v4.1-flash-free","providerID":"opencode"},"tokens":{"input":1000,"output":0,"reasoning":0,"cache":{"read":0,"write":0}},"cost":0}"#),
        SessionRow(type: "assistant", time: 1_791_703_016_397, data: #"{"model":{"id":"nvidia/nemotron-3-super-120b-a12b:free","providerID":"openrouter"},"tokens":{"input":100000,"output":0,"reasoning":0,"cache":{"read":0,"write":0}},"cost":0}"#),
        SessionRow(type: "user", time: 1_791_703_016_397, data: #"{"model":{"id":"not-a-model","providerID":"x"},"tokens":{"input":999999,"output":0,"reasoning":0,"cache":{"read":0,"write":0}},"cost":0}"#),
    ]

    /// The facts that `boundaryRows` produce at the reference clock.
    static let expectedFacts = [
        UsageFact(label: "Last 5 hours", value: "160 tokens · $0.50"),
        UsageFact(label: "Today", value: "690 tokens · $0.85"),
        UsageFact(label: "This week", value: "2.23k tokens · $2.05"),
    ]

    /// The provider's calendar: UTC with Monday as the first weekday, as in the other OpenCode suites.
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    /// A fresh folder under the system temporary folder, standing in for the home folder. Never the real home folder.
    private func makeHome() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-p9-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The environment of a run: real files and processes, the fake keychain, a fake HTTP client that records every request,
    /// the fixed reference clock, and `home` as the home folder.
    private func environment(home: URL, http: FakeHTTPClient) -> ProviderEnvironment {
        ProviderEnvironment(
            http: http,
            files: LiveFileAccess(),
            keychain: FakeKeychain(),
            processes: LiveProcessRunner(),
            homeDirectory: home,
            now: { TestEnvironment.referenceNow }
        )
    }

    /// Creates a database at `url` with OpenCode's `message` table holding `rows`, through the system's sqlite3.
    private func makeDatabase(at url: URL, rows: [Row]) async throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var script = "CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL, data TEXT NOT NULL);\n"
        for (index, row) in rows.enumerated() {
            script += "INSERT INTO message VALUES ('message-\(index)', 'session', \(row.time), \(row.time), '\(row.data)');\n"
        }
        let created = try await LiveProcessRunner().run(
            executable: OpenCodeDatabase.sqlite,
            arguments: [url.path],
            stdin: Data(script.utf8),
            timeout: 20
        )
        #expect(created.exitCode == 0)
    }

    /// Creates a database at `url` with OpenCode's current `session_message` table holding `rows`, through the system's
    /// sqlite3.
    private func makeCurrentDatabase(at url: URL, rows: [SessionRow]) async throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var script = "CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, type TEXT NOT NULL, seq INTEGER NOT NULL, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL, data TEXT NOT NULL);\n"
        for (index, row) in rows.enumerated() {
            script += "INSERT INTO session_message VALUES ('message-\(index)', 'session', '\(row.type)', \(index), \(row.time), \(row.time), '\(row.data)');\n"
        }
        let created = try await LiveProcessRunner().run(
            executable: OpenCodeDatabase.sqlite,
            arguments: [url.path],
            stdin: Data(script.utf8),
            timeout: 20
        )
        #expect(created.exitCode == 0)
    }

    /// `true` when the span has exactly `tokens` and a cost within a millionth of a dollar of `cost`.
    private func isSpan(_ span: OpenCodeSpan, tokens: Int, cost: Double) -> Bool {
        span.tokens == tokens && abs(span.cost - cost) < 1e-6
    }

    @Test func theStatementCountsEachPeriodOfARealDatabase() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let http = FakeHTTPClient()
        let env = environment(home: home, http: http)
        let database = OpenCodePaths.defaultDatabase(in: env)
        try await makeDatabase(at: database, rows: Self.boundaryRows)

        let periods = OpenCodePeriods(now: TestEnvironment.referenceNow, calendar: calendar)
        let totals = try await OpenCodeDatabase.totals(at: database, periods: periods, in: env)

        // Five hours: the row at the cut-off, 100 + 50 + 1000 + 10 tokens. Today adds 200 and 330; the week adds 440 and 1 100.
        // Cache reads stay in their own column. 100 input + 50 output + 10 cache write.
        #expect(isSpan(totals.fiveHours, tokens: 160, cost: 0.5))
        #expect(isSpan(totals.today, tokens: 690, cost: 0.85))
        #expect(isSpan(totals.week, tokens: 2_230, cost: 2.05))
        // No row names a provider, so no OpenRouter message was counted today.
        #expect(totals.usedOpenRouterToday == false)
    }

    @Test func theFixtureMessageIsCountedWithoutItsReasoningTokens() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let env = environment(home: home, http: FakeHTTPClient())
        let database = OpenCodePaths.defaultDatabase(in: env)
        // The fixture message was created after midnight and before the five-hour cut-off.
        try await makeDatabase(at: database, rows: [Row(time: 1_791_703_016_397, data: OpenCodeFixtures.messageData)])

        let periods = OpenCodePeriods(now: TestEnvironment.referenceNow, calendar: calendar)
        let totals = try await OpenCodeDatabase.totals(at: database, periods: periods, in: env)

        // 1200 input + 340 output. The 56 000 cache reads are not usage. The 120 reasoning tokens are part of the output count.
        #expect(totals.fiveHours == .zero)
        #expect(isSpan(totals.today, tokens: 1_540, cost: 0.0123))
        #expect(isSpan(totals.week, tokens: 1_540, cost: 0.0123))
        // The fixture message names its model, so the models column of the legacy statement has it.
        #expect(totals.models == [OpenCodeModelUse(providerID: "opencode", modelID: "nemotron-3-ultra-free", tokens: 1_540)])
    }

    @Test func theCurrentSchemaIsReadWithItsModels() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let env = environment(home: home, http: FakeHTTPClient())
        let database = OpenCodePaths.defaultDatabase(in: env)
        try await makeCurrentDatabase(at: database, rows: Self.sessionRows)

        let periods = OpenCodePeriods(now: TestEnvironment.referenceNow, calendar: calendar)
        let totals = try await OpenCodeDatabase.totals(at: database, periods: periods, in: env)

        // The fixture message and its second row are one model: 1 540 + 1 000 tokens. Cache reads are not usage.
        #expect(totals.fiveHours == .zero)
        #expect(isSpan(totals.today, tokens: 102_540, cost: 0.0123))
        #expect(isSpan(totals.week, tokens: 102_540, cost: 0.0123))
        #expect(totals.usedOpenRouterToday)
        #expect(totals.models == [
            OpenCodeModelUse(providerID: "openrouter", modelID: "nvidia/nemotron-3-super-120b-a12b:free", tokens: 100_000),
            OpenCodeModelUse(providerID: "opencode", modelID: "deepseek-v4.1-flash-free", tokens: 2_540),
        ])
    }

    @Test func theCurrentTableWinsWhenBothExist() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let env = environment(home: home, http: FakeHTTPClient())
        let database = OpenCodePaths.defaultDatabase(in: env)
        try await makeCurrentDatabase(at: database, rows: Self.sessionRows)
        // The legacy table holds a row that would change every figure; the current statement answers first, so it is
        // never read.
        let legacyRow = #"{"role":"assistant","cost":9.99,"tokens":{"input":999999,"output":0,"reasoning":0,"cache":{"read":0,"write":0}}}"#
        var script = "CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL, data TEXT NOT NULL);\n"
        script += "INSERT INTO message VALUES ('message-0', 'session', 1_791_734_000_000, 1_791_734_000_000, '\(legacyRow)');\n"
        let appended = try await LiveProcessRunner().run(
            executable: OpenCodeDatabase.sqlite,
            arguments: [database.path],
            stdin: Data(script.utf8),
            timeout: 20
        )
        #expect(appended.exitCode == 0)

        let periods = OpenCodePeriods(now: TestEnvironment.referenceNow, calendar: calendar)
        let totals = try await OpenCodeDatabase.totals(at: database, periods: periods, in: env)
        #expect(isSpan(totals.today, tokens: 102_540, cost: 0.0123))
        #expect(totals.models.first?.modelID == "nvidia/nemotron-3-super-120b-a12b:free")
    }

    @Test func anEmptyDatabaseIsZeroUsageInEveryPeriod() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let env = environment(home: home, http: FakeHTTPClient())
        let database = OpenCodePaths.defaultDatabase(in: env)
        try await makeDatabase(at: database, rows: [])

        let periods = OpenCodePeriods(now: TestEnvironment.referenceNow, calendar: calendar)
        let totals = try await OpenCodeDatabase.totals(at: database, periods: periods, in: env)
        #expect(totals == .zero)
    }

    @Test func aDatabasePathWithQuotesAndSemicolonsIsPassedWithoutBeingReadAsSQL() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        // Quotes, a semicolon and a comment marker: a path that would break a statement if it were spliced into it.
        let name = "opencode 'db'); DROP TABLE message; --.sqlite"
        try await makeDatabase(at: home.appendingPathComponent(name), rows: Self.boundaryRows)
        let account = AgentAccount(name: "OpenCode", provider: .openCode, settings: [
            ProviderSettingKey.databasePath: "~/" + name,
        ])

        let http = FakeHTTPClient()
        let reading = try await OpenCodeProvider(calendar: calendar).fetchUsage(for: account, in: environment(home: home, http: http))
        #expect(reading.facts == Self.expectedFacts)
    }

    @Test func theReadingOfARealDatabaseGivesItsFactsAndMakesNoRequest() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let http = FakeHTTPClient()
        let env = environment(home: home, http: http)
        try await makeDatabase(at: OpenCodePaths.defaultDatabase(in: env), rows: Self.boundaryRows)

        let reading = try await OpenCodeProvider(calendar: calendar).fetchUsage(for: OpenCodeRig.account(), in: env)
        #expect(reading.facts == Self.expectedFacts)
        #expect(reading.windows.isEmpty)
        // No key is saved in this home folder, so the OpenRouter request is never made.
        #expect(http.requests.isEmpty)
    }

    @Test func aFileThatIsNotADatabaseIsUnreadable() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let env = environment(home: home, http: FakeHTTPClient())
        let database = OpenCodePaths.defaultDatabase(in: env)
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("This is not an SQLite database.\n".utf8).write(to: database)

        var failure: ProviderError?
        do {
            _ = try await OpenCodeProvider(calendar: calendar).fetchUsage(for: OpenCodeRig.account(), in: env)
        } catch let error as ProviderError {
            failure = error
        }
        #expect(failure == .invalidResponse("OpenCode’s database could not be read."))
    }
}
