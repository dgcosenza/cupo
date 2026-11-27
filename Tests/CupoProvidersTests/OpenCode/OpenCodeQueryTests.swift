import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The statement Cupo sends to OpenCode's database, the calendar boundaries it is built from, and the tool call that runs it.
@Suite struct OpenCodeQueryTests {
    /// The statement for a current database, for the reference clock in the rig's UTC calendar. Its boundaries are
    /// 2026-10-11 10:53:20 UTC (five hours back), 2026-10-11 00:00 UTC (today) and 2026-10-05 00:00 UTC (the Monday that
    /// starts the week), in milliseconds.
    static let referenceStatement = """
    SELECT COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN input_tokens + output_tokens + cache_read_tokens + cache_write_tokens END), 0) AS tokens_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN input_tokens END), 0) AS input_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN output_tokens END), 0) AS output_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN cache_read_tokens END), 0) AS cache_read_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN cache_write_tokens END), 0) AS cache_write_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN cost_usd END), 0) AS cost_5h,
      COUNT(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN 1 END) AS messages_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN input_tokens + output_tokens + cache_read_tokens + cache_write_tokens END), 0) AS tokens_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN input_tokens END), 0) AS input_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN output_tokens END), 0) AS output_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN cache_read_tokens END), 0) AS cache_read_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN cache_write_tokens END), 0) AS cache_write_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN cost_usd END), 0) AS cost_today,
      COUNT(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN 1 END) AS messages_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN input_tokens + output_tokens + cache_read_tokens + cache_write_tokens END), 0) AS tokens_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN input_tokens END), 0) AS input_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN output_tokens END), 0) AS output_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN cache_read_tokens END), 0) AS cache_read_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN cache_write_tokens END), 0) AS cache_write_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN cost_usd END), 0) AS cost_week,
      COUNT(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN 1 END) AS messages_week,
      COUNT(CASE WHEN role = 'assistant' AND created >= 1791676800000 AND provider = 'openrouter' THEN 1 END) AS openrouter_today,
      (
      SELECT json_group_array(json_object('provider', provider, 'id', id, 'tokens', tokens))
      FROM (
        SELECT json_extract(data, '$.model.providerID') AS provider,
          json_extract(data, '$.model.id') AS id,
          SUM(COALESCE(json_extract(data, '$.tokens.input'), 0)
            + COALESCE(json_extract(data, '$.tokens.output'), 0)
            + COALESCE(json_extract(data, '$.tokens.cache.read'), 0)
            + COALESCE(json_extract(data, '$.tokens.cache.write'), 0)) AS tokens
        FROM session_message
        WHERE json_valid(data) AND type = 'assistant' AND time_created >= 1791158400000
          AND json_extract(data, '$.model.id') IS NOT NULL
        GROUP BY json_extract(data, '$.model.providerID'), json_extract(data, '$.model.id')
      )
    ) AS models_week
    FROM (
      SELECT time_created AS created,
        type AS role,
        json_extract(data, '$.model.providerID') AS provider,
        COALESCE(json_extract(data, '$.tokens.input'), 0) AS input_tokens,
        COALESCE(json_extract(data, '$.tokens.output'), 0) AS output_tokens,
        COALESCE(json_extract(data, '$.tokens.cache.read'), 0) AS cache_read_tokens,
        COALESCE(json_extract(data, '$.tokens.cache.write'), 0) AS cache_write_tokens,
        COALESCE(json_extract(data, '$.cost'), 0) AS cost_usd
      FROM session_message
      WHERE time_created >= 1791158400000 AND json_valid(data)
    )
    """

    /// The statement for a legacy database, for the same clock. Its table is `message`, its role and its model come from
    /// the JSON data, and its boundaries are the same.
    static let legacyStatement = """
    SELECT COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN input_tokens + output_tokens + cache_read_tokens + cache_write_tokens END), 0) AS tokens_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN input_tokens END), 0) AS input_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN output_tokens END), 0) AS output_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN cache_read_tokens END), 0) AS cache_read_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN cache_write_tokens END), 0) AS cache_write_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN cost_usd END), 0) AS cost_5h,
      COUNT(CASE WHEN role = 'assistant' AND created >= 1791716000000 THEN 1 END) AS messages_5h,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN input_tokens + output_tokens + cache_read_tokens + cache_write_tokens END), 0) AS tokens_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN input_tokens END), 0) AS input_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN output_tokens END), 0) AS output_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN cache_read_tokens END), 0) AS cache_read_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN cache_write_tokens END), 0) AS cache_write_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN cost_usd END), 0) AS cost_today,
      COUNT(CASE WHEN role = 'assistant' AND created >= 1791676800000 THEN 1 END) AS messages_today,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN input_tokens + output_tokens + cache_read_tokens + cache_write_tokens END), 0) AS tokens_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN input_tokens END), 0) AS input_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN output_tokens END), 0) AS output_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN cache_read_tokens END), 0) AS cache_read_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN cache_write_tokens END), 0) AS cache_write_week,
      COALESCE(SUM(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN cost_usd END), 0) AS cost_week,
      COUNT(CASE WHEN role = 'assistant' AND created >= 1791158400000 THEN 1 END) AS messages_week,
      COUNT(CASE WHEN role = 'assistant' AND created >= 1791676800000 AND provider = 'openrouter' THEN 1 END) AS openrouter_today,
      (
      SELECT json_group_array(json_object('provider', provider, 'id', id, 'tokens', tokens))
      FROM (
        SELECT json_extract(data, '$.providerID') AS provider,
          json_extract(data, '$.modelID') AS id,
          SUM(COALESCE(json_extract(data, '$.tokens.input'), 0)
            + COALESCE(json_extract(data, '$.tokens.output'), 0)
            + COALESCE(json_extract(data, '$.tokens.cache.read'), 0)
            + COALESCE(json_extract(data, '$.tokens.cache.write'), 0)) AS tokens
        FROM message
        WHERE json_valid(data) AND json_extract(data, '$.role') = 'assistant' AND time_created >= 1791158400000
          AND json_extract(data, '$.modelID') IS NOT NULL
        GROUP BY json_extract(data, '$.providerID'), json_extract(data, '$.modelID')
      )
    ) AS models_week
    FROM (
      SELECT time_created AS created,
        json_extract(data, '$.role') AS role,
        json_extract(data, '$.providerID') AS provider,
        COALESCE(json_extract(data, '$.tokens.input'), 0) AS input_tokens,
        COALESCE(json_extract(data, '$.tokens.output'), 0) AS output_tokens,
        COALESCE(json_extract(data, '$.tokens.cache.read'), 0) AS cache_read_tokens,
        COALESCE(json_extract(data, '$.tokens.cache.write'), 0) AS cache_write_tokens,
        COALESCE(json_extract(data, '$.cost'), 0) AS cost_usd
      FROM message
      WHERE time_created >= 1791158400000 AND json_valid(data)
    )
    """

    /// The reference clock's periods in the rig's calendar, as the provider computes them.
    private func referencePeriods(_ rig: OpenCodeRig) -> OpenCodePeriods {
        OpenCodePeriods(now: TestEnvironment.referenceNow, calendar: rig.calendar)
    }

    // MARK: The statement

    @Test func theStatementIsTheExpectedTextForTheReferenceClock() {
        let rig = OpenCodeRig()
        #expect(OpenCodeQuery.sql(for: referencePeriods(rig)) == Self.referenceStatement)
    }

    @Test func theLegacyStatementIsTheExpectedTextForTheReferenceClock() {
        let rig = OpenCodeRig()
        #expect(OpenCodeQuery.legacySQL(for: referencePeriods(rig)) == Self.legacyStatement)
    }

    @Test func theLegacyStatementIsSentWhenTheCurrentStatementFails() async throws {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.answerQueries(inOrder: [
            ("Error: in prepare, no such table: session_message", 1),
            (OpenCodeFixtures.usageRow, 0),
        ])
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts.first == UsageFact(label: "Last 5 hours", value: "1.25M tokens · $0.42"))

        let runs = rig.runs.runs
        #expect(runs.count == 2)
        #expect(runs.first?.arguments[3] == Self.referenceStatement)
        #expect(runs.last?.arguments[3] == Self.legacyStatement)
    }

    @Test func sqliteRunsReadOnlyWithThePathAsItsOwnArgumentAndWithoutStdin() async throws {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.answerQueries("[]")
        _ = try await rig.reading(for: OpenCodeRig.account())

        let runs = rig.runs.runs
        #expect(runs.count == 1)
        let run = try #require(runs.first)
        #expect(run.executable == URL(fileURLWithPath: "/usr/bin/sqlite3"))
        #expect(run.arguments == ["-readonly", "-json", "/Users/tester/.local/share/opencode/opencode.db", Self.referenceStatement])
        #expect(run.stdin == nil)
        #expect(run.timeout == 20)
    }

    @Test func aSettingCanNeverReachTheStatementText() async throws {
        let rig = OpenCodeRig()
        let hostile = "x'; DROP TABLE message; --"
        let path = "/Users/tester/vault/\(hostile).db"
        rig.addDatabase(at: URL(fileURLWithPath: path))
        rig.answerQueries("[]")
        let account = OpenCodeRig.account(settings: [
            ProviderSettingKey.databasePath: path,
            ProviderSettingKey.dailyTokenBudget: hostile,
            ProviderSettingKey.weeklyTokenBudget: hostile,
        ])
        _ = try await rig.reading(for: account)

        let run = try #require(rig.runs.runs.first)
        #expect(run.arguments[2] == path)
        #expect(run.arguments[3] == Self.referenceStatement)
        #expect(!run.arguments[3].contains("DROP"))
    }

    @Test func theFixtureMessagesHoldTheFieldsThatTheStatementsRead() throws {
        let message = try JSONValue.parse(OpenCodeFixtures.messageData)
        #expect(message["role"].stringValue == "assistant")
        #expect(message["cost"].doubleValue == 0.0123)
        #expect(message["tokens"]["input"].intValue == 1200)
        #expect(message["tokens"]["output"].intValue == 340)
        #expect(message["tokens"]["reasoning"].intValue == 120)
        #expect(message["tokens"]["cache"]["read"].intValue == 56000)
        #expect(message["tokens"]["cache"]["write"].intValue == 0)
        #expect(message["providerID"].stringValue == "opencode")
        #expect(message["modelID"].stringValue == "nemotron-3-ultra-free")

        let session = try JSONValue.parse(OpenCodeFixtures.sessionMessageData)
        #expect(session["model"]["providerID"].stringValue == "opencode")
        #expect(session["model"]["id"].stringValue == "deepseek-v4.1-flash-free")
        #expect(session["cost"].doubleValue == 0.0123)
        #expect(session["tokens"]["input"].intValue == 1200)
        #expect(session["tokens"]["cache"]["write"].intValue == 0)

        // Each statement reads every field its total needs, and never the reasoning count, which the output count includes.
        let sql = OpenCodeQuery.sql(for: referencePeriods(OpenCodeRig()))
        for path in ["'$.model.providerID'", "'$.model.id'", "'$.cost'", "'$.tokens.input'", "'$.tokens.output'", "'$.tokens.cache.read'", "'$.tokens.cache.write'"] {
            #expect(sql.contains(path), "\(path)")
        }
        #expect(sql.contains("type AS role"))
        #expect(sql.contains("AS openrouter_today"))
        #expect(sql.contains("FROM session_message"))
        #expect(!sql.contains("reasoning"))

        let legacy = OpenCodeQuery.legacySQL(for: referencePeriods(OpenCodeRig()))
        for path in ["'$.role'", "'$.providerID'", "'$.modelID'", "'$.cost'"] {
            #expect(legacy.contains(path), "\(path)")
        }
        #expect(legacy.contains("FROM message"))
        #expect(legacy.contains("AS openrouter_today"))
        #expect(!legacy.contains("reasoning"))
    }

    // MARK: The calendar boundaries

    @Test func theFiveHoursDayAndWeekFollowTheCalendarAndStartAtTheExpectedInstants() {
        let rig = OpenCodeRig()
        let periods = referencePeriods(rig)
        #expect(periods.now == TestEnvironment.referenceNow)
        #expect(OpenCodePeriods.milliseconds(periods.fiveHoursStart) == 1_791_716_000_000)
        #expect(OpenCodePeriods.milliseconds(periods.dayStart) == 1_791_676_800_000)
        #expect(OpenCodePeriods.milliseconds(periods.weekStart) == 1_791_158_400_000)
        #expect(periods.earliestMilliseconds == 1_791_158_400_000)
    }

    @Test func theBoundariesCrossMidnightAndTheWeekBoundaryInEachTimeZoneAndFirstWeekday() throws {
        // Monday 00:30 in Buenos Aires: the five hours begin on the Sunday, and the week begins on Monday or on Sunday.
        let buenosAires = "America/Argentina/Buenos_Aires"
        let tokyo = "Asia/Tokyo"
        let cases: [BoundaryCase] = [
            BoundaryCase(zone: buenosAires, firstWeekday: 2,
                now: Moment(2026, 10, 12, 0, 30), fiveHours: Moment(2026, 10, 11, 19, 30),
                dayStart: Moment(2026, 10, 12, 0, 0), dayEnd: Moment(2026, 10, 13, 0, 0),
                weekStart: Moment(2026, 10, 12, 0, 0), weekEnd: Moment(2026, 10, 19, 0, 0)),
            BoundaryCase(zone: buenosAires, firstWeekday: 1,
                now: Moment(2026, 10, 12, 0, 30), fiveHours: Moment(2026, 10, 11, 19, 30),
                dayStart: Moment(2026, 10, 12, 0, 0), dayEnd: Moment(2026, 10, 13, 0, 0),
                weekStart: Moment(2026, 10, 11, 0, 0), weekEnd: Moment(2026, 10, 18, 0, 0)),
            BoundaryCase(zone: tokyo, firstWeekday: 2,
                now: Moment(2026, 10, 12, 0, 30), fiveHours: Moment(2026, 10, 11, 19, 30),
                dayStart: Moment(2026, 10, 12, 0, 0), dayEnd: Moment(2026, 10, 13, 0, 0),
                weekStart: Moment(2026, 10, 12, 0, 0), weekEnd: Moment(2026, 10, 19, 0, 0)),
            BoundaryCase(zone: tokyo, firstWeekday: 1,
                now: Moment(2026, 10, 12, 0, 30), fiveHours: Moment(2026, 10, 11, 19, 30),
                dayStart: Moment(2026, 10, 12, 0, 0), dayEnd: Moment(2026, 10, 13, 0, 0),
                weekStart: Moment(2026, 10, 11, 0, 0), weekEnd: Moment(2026, 10, 18, 0, 0)),
            // Sunday 23:30 in Buenos Aires: the day and the week are both about to change.
            BoundaryCase(zone: buenosAires, firstWeekday: 2,
                now: Moment(2026, 10, 11, 23, 30), fiveHours: Moment(2026, 10, 11, 18, 30),
                dayStart: Moment(2026, 10, 11, 0, 0), dayEnd: Moment(2026, 10, 12, 0, 0),
                weekStart: Moment(2026, 10, 5, 0, 0), weekEnd: Moment(2026, 10, 12, 0, 0)),
            BoundaryCase(zone: buenosAires, firstWeekday: 1,
                now: Moment(2026, 10, 11, 23, 30), fiveHours: Moment(2026, 10, 11, 18, 30),
                dayStart: Moment(2026, 10, 11, 0, 0), dayEnd: Moment(2026, 10, 12, 0, 0),
                weekStart: Moment(2026, 10, 11, 0, 0), weekEnd: Moment(2026, 10, 18, 0, 0)),
        ]
        for expected in cases {
            let calendar = try boundaryCalendar(zone: expected.zone, firstWeekday: expected.firstWeekday)
            let now = try expected.now.date(in: calendar)
            let periods = OpenCodePeriods(now: now, calendar: calendar)
            let label = "\(expected.zone), first weekday \(expected.firstWeekday)"
            let fiveHours = try expected.fiveHours.date(in: calendar)
            let dayStart = try expected.dayStart.date(in: calendar)
            let dayEnd = try expected.dayEnd.date(in: calendar)
            let weekStart = try expected.weekStart.date(in: calendar)
            let weekEnd = try expected.weekEnd.date(in: calendar)
            #expect(periods.fiveHoursStart == fiveHours, "\(label): five hours")
            #expect(periods.dayStart == dayStart, "\(label): day start")
            #expect(periods.dayEnd == dayEnd, "\(label): day end")
            #expect(periods.weekStart == weekStart, "\(label): week start")
            #expect(periods.weekEnd == weekEnd, "\(label): week end")
        }
    }

    @Test func theEarliestBoundaryIsTheFirstInstantTheStatementReads() throws {
        let calendar = try boundaryCalendar(zone: "America/Argentina/Buenos_Aires", firstWeekday: 2)
        let now = try Moment(2026, 10, 12, 0, 30).date(in: calendar)
        let periods = OpenCodePeriods(now: now, calendar: calendar)
        // The five hours begin on the previous day, so they set the earliest instant the statement reads.
        #expect(periods.earliestMilliseconds == OpenCodePeriods.milliseconds(periods.fiveHoursStart))
    }

    @Test func theFreeAllowanceResetsAtTheNextMidnightInUTC() {
        let afterNoon = Date(timeIntervalSince1970: 1_791_734_000)
        #expect(OpenCodePeriods.nextUTCMidnight(after: afterNoon) == Date(timeIntervalSince1970: 1_791_763_200))
        let atMidnight = Date(timeIntervalSince1970: 1_791_763_200)
        #expect(OpenCodePeriods.nextUTCMidnight(after: atMidnight) == Date(timeIntervalSince1970: 1_791_849_600))
        let justBefore = Date(timeIntervalSince1970: 1_791_849_599)
        #expect(OpenCodePeriods.nextUTCMidnight(after: justBefore) == Date(timeIntervalSince1970: 1_791_849_600))
    }

    // MARK: Helpers

    /// A wall-clock time, written as the components a test reads in a calendar.
    struct Moment {
        let year: Int
        let month: Int
        let day: Int
        let hour: Int
        let minute: Int

        init(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) {
            self.year = year
            self.month = month
            self.day = day
            self.hour = hour
            self.minute = minute
        }

        /// This time in `calendar`, which decides its zone.
        func date(in calendar: Calendar) throws -> Date {
            let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
            return try #require(calendar.date(from: components))
        }
    }

    /// One expected set of boundaries, with the zone and first weekday they are computed in.
    struct BoundaryCase {
        let zone: String
        let firstWeekday: Int
        let now: Moment
        let fiveHours: Moment
        let dayStart: Moment
        let dayEnd: Moment
        let weekStart: Moment
        let weekEnd: Moment
    }

    /// A Gregorian calendar in `zone` whose weeks begin on `firstWeekday`.
    private func boundaryCalendar(zone: String, firstWeekday: Int) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        calendar.firstWeekday = firstWeekday
        return calendar
    }
}
