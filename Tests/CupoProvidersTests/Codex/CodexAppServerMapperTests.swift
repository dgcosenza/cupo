import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The app-server conversation of the Codex CLI: the request lines, the reply search and the reply mapping.
@Suite struct CodexAppServerMapperTests {
    private let rejected = "Codex could not report its limits. Run `codex login`."
    private let unreadable = "Codex sent a response Cupo could not read."
    private let noLimits = "This ChatGPT plan reports no Codex limits."
    private let now = TestEnvironment.referenceNow

    /// The error `reading(from:now:)` throws for the reply `line`, or `nil` when it returns a reading.
    private func failure(_ line: String) -> ProviderError? {
        guard let parsed = try? JSONValue.parse(line) else { return nil }
        do {
            _ = try CodexAppServerMapper.reading(from: parsed, now: now)
            return nil
        } catch {
            return error as? ProviderError
        }
    }

    /// The reading `reading(from:now:)` returns for the reply `line` at `at`.
    private func mapped(_ line: String, at instant: Date? = nil) throws -> ProviderReading {
        try CodexAppServerMapper.reading(from: JSONValue.parse(line), now: instant ?? now)
    }

    @Test func requestLinesAreExactlyTheSpecifiedThree() {
        #expect(CodexAppServerMapper.requestLines == [
            #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"clientInfo":{"name":"cupo","title":"Cupo","version":"1.0"}}}"#,
            #"{"jsonrpc":"2.0","method":"initialized"}"#,
            #"{"jsonrpc":"2.0","id":1,"method":"account/rateLimits/read"}"#,
        ])
    }

    @Test func replyFixtureMapsEveryValue() throws {
        let line = try #require(CodexFixtures.appServerLines.first { CodexAppServerMapper.isReplyLine($0) })
        let reading = try mapped(line)
        #expect(reading.windows == [
            QuotaWindow(
                id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.22,
                resetsAt: Date(timeIntervalSince1970: 1_791_751_107), duration: 18_000
            ),
            QuotaWindow(
                id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.11,
                resetsAt: Date(timeIntervalSince1970: 1_792_295_866), duration: 604_800
            ),
        ])
        #expect(reading.planName == "Plus")
        #expect(reading.accountLabel == nil)
        #expect(reading.facts == [UsageFact(label: "Limit resets available", value: "2")])
        #expect(reading.source == .cliBridge)
        #expect(reading.dataAsOf == nil)
    }

    @Test func replyIsFoundAmongNotificationsAndOtherIDs() throws {
        let found = try #require(CodexAppServerMapper.reply(in: CodexFixtures.appServerLines))
        #expect(found["id"] == .number(1))
        #expect(found["result"]["rateLimits"]["primary"]["usedPercent"] == .number(22))
    }

    @Test func replyIsFoundWhereverItSits() throws {
        let lines = [
            #"{"id":1,"result":{"rateLimits":{"planType":"pro"}}}"#,
            #"{"method":"account/updated","params":{}}"#,
        ]
        let found = try #require(CodexAppServerMapper.reply(in: lines))
        #expect(found["result"]["rateLimits"]["planType"] == .string("pro"))
    }

    @Test func conversationWithoutReplyFindsNothing() {
        let lines = Array(CodexFixtures.appServerLines.prefix(3))
        #expect(CodexAppServerMapper.reply(in: lines) == nil)
        #expect(CodexAppServerMapper.reply(in: []) == nil)
    }

    @Test func onlyTheNumericIDOneCompletesTheConversation() {
        #expect(CodexAppServerMapper.isReplyLine(#"{"id":1,"result":{}}"#))
        #expect(CodexAppServerMapper.isReplyLine(#"{"id":1.0,"result":{}}"#))
        #expect(!CodexAppServerMapper.isReplyLine(#"{"id":"1","result":{}}"#))
        #expect(!CodexAppServerMapper.isReplyLine(#"{"id":true,"result":{}}"#))
        #expect(!CodexAppServerMapper.isReplyLine(#"{"id":null,"result":{}}"#))
        #expect(!CodexAppServerMapper.isReplyLine(#"{"id":0,"result":{}}"#))
        #expect(!CodexAppServerMapper.isReplyLine(#"{"id":10,"result":{}}"#))
        #expect(!CodexAppServerMapper.isReplyLine(#"{"id":1.5,"result":{}}"#))
        #expect(!CodexAppServerMapper.isReplyLine(#"{"method":"account/updated"}"#))
        #expect(!CodexAppServerMapper.isReplyLine(#"[1]"#))
        #expect(!CodexAppServerMapper.isReplyLine("not json"))
        #expect(!CodexAppServerMapper.isReplyLine(""))
    }

    @Test func stringIDReplyIsNotTheReply() {
        let lines = [#"{"id":"1","result":{"rateLimits":{"planType":"pro"}}}"#]
        #expect(CodexAppServerMapper.reply(in: lines) == nil)
    }

    @Test func errorMemberMeansTheCLICouldNotReport() {
        #expect(failure(#"{"id":1,"error":{"code":-32000,"message":"signed out"}}"#) == .needsAuthentication(rejected))
    }

    @Test func nullErrorMemberIsNoError() throws {
        let line = #"{"id":1,"error":null,"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":300}}}}"#
        let reading = try mapped(line)
        #expect(reading.windows.map(\.id) == ["five_hour"])
    }

    @Test func replyWithoutAnObjectResultIsUnreadable() {
        #expect(failure(#"{"id":1}"#) == .invalidResponse(unreadable))
        #expect(failure(#"{"id":1,"result":"ok"}"#) == .invalidResponse(unreadable))
    }

    @Test func resultWithoutRateLimitsIsUnavailable() {
        #expect(failure(#"{"id":1,"result":{"ordinaryUsageAllowed":true}}"#) == .unavailable(noLimits))
        #expect(failure(#"{"id":1,"result":{"rateLimits":{"primary":null,"secondary":null}}}"#) == .unavailable(noLimits))
    }

    @Test func cliWindowsAreClassifiedByDurationNotPosition() throws {
        let swapped = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":11,"windowDurationMins":10080,"resetsAt":1792295866},"secondary":{"usedPercent":22,"windowDurationMins":300,"resetsAt":1791751107},"planType":"plus"}}}"#
        let reading = try mapped(swapped)
        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(reading.windows.map(\.usedFraction) == [0.22, 0.11])
        #expect(reading.windows.map(\.duration) == [18_000, 604_800])
    }

    @Test func minutesAreConvertedToSeconds() throws {
        let line = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":3,"windowDurationMins":90,"resetsAt":1791751107}}}}"#
        let reading = try mapped(line)
        #expect(reading.windows.first?.id == "window_5400")
        #expect(reading.windows.first?.title == "1.5-hour window")
        #expect(reading.windows.first?.duration == 5_400)
    }

    @Test func missingDurationFallsBackToThePosition() throws {
        let line = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":22,"resetsAt":1791751107},"secondary":{"usedPercent":11,"resetsAt":1792295866}}}}"#
        let reading = try mapped(line)
        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
    }

    @Test func windowWithoutNumericUsedPercentIsSkipped() throws {
        let line = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":"high","windowDurationMins":300},"secondary":{"usedPercent":11,"windowDurationMins":10080}}}}"#
        let reading = try mapped(line)
        #expect(reading.windows.map(\.id) == ["weekly"])
    }

    @Test func absentResetTimeLeavesTheResetUnknown() throws {
        let line = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":22,"windowDurationMins":300}}}}"#
        let reading = try mapped(line)
        #expect(reading.windows.first?.resetsAt == nil)
    }

    @Test func planTypeAbsentIsNilAndZeroResetCreditsGiveNoFact() throws {
        let line = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":22,"windowDurationMins":300}},"rateLimitResetCredits":{"availableCount":0}}}"#
        let reading = try mapped(line)
        #expect(reading.planName == nil)
        #expect(reading.facts.isEmpty)
    }

    // MARK: Windows that have not started (P11.4)

    /// The reply of a CLI whose one window (five hours long, `usedPercent` used) resets at `reset`.
    private func replyLine(usedPercent: Int, resetsAt reset: Date) -> String {
        let unix = Int(reset.timeIntervalSince1970)
        return #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":\#(usedPercent),"windowDurationMins":300,"resetsAt":\#(unix)}}}}"#
    }

    @Test func anUnusedCLIWindowWhoseResetIsOneWindowAwayHasNoResetAndTheNote() throws {
        let line = replyLine(usedPercent: 0, resetsAt: now.addingTimeInterval(18_000))
        let reading = try mapped(line)
        let window = try #require(reading.windows.first)
        #expect(window.id == "five_hour")
        #expect(window.resetsAt == nil)
        #expect(window.note == WindowNotes.notStarted)
        #expect(window.duration == 18_000)
    }

    @Test func theResetOfAnUnusedCLIWindowIsNotAResetTimeAtAnyRefresh() throws {
        let later = now.addingTimeInterval(300)
        let first = try mapped(replyLine(usedPercent: 0, resetsAt: now.addingTimeInterval(18_000)))
        let second = try mapped(replyLine(usedPercent: 0, resetsAt: later.addingTimeInterval(18_000)), at: later)
        #expect(first.windows.first?.resetsAt == nil)
        #expect(second.windows.first?.resetsAt == nil)
    }

    @Test func aUsedCLIWindowKeepsItsReset() throws {
        let reset = now.addingTimeInterval(18_000)
        let reading = try mapped(replyLine(usedPercent: 3, resetsAt: reset))
        let window = try #require(reading.windows.first)
        #expect(window.resetsAt == Date(timeIntervalSince1970: Double(Int(reset.timeIntervalSince1970))))
        #expect(window.note == nil)
    }
}
