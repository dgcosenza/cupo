import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Malformed, mistyped, null, empty and out-of-range input to the Codex sign-in reader, the usage mapper and the
/// CLI reply mapper. Each case must yield the specified `ProviderError` or a degraded reading, and none may trap.
@Suite struct CodexMalformedInputTests {
    private let provider = CodexProvider()
    private let now = TestEnvironment.referenceNow
    private let cliURL = URL(fileURLWithPath: "/usr/local/bin/codex")
    private let unreadable = "Codex sent a response Cupo could not read."
    private let noLimits = "This ChatGPT plan reports no Codex limits."
    private let rejected = "Codex could not report its limits. Run `codex login`."
    private let signedOut = "Codex is signed out. Run `codex login`."

    // MARK: - Helpers

    /// The error the usage mapper throws for the 200 body `json`, or `nil` when it returns a reading.
    private func failure(_ json: String) -> ProviderError? {
        do {
            _ = try CodexUsageMapper.reading(fromUsageBody: Data(json.utf8), now: now)
            return nil
        } catch {
            return error as? ProviderError
        }
    }

    /// The reading the usage mapper returns for the 200 body `json`.
    private func reading(_ json: String) throws -> ProviderReading {
        try CodexUsageMapper.reading(fromUsageBody: Data(json.utf8), now: now)
    }

    /// The error the reply mapper throws for the CLI reply `line`, or `nil` when it returns a reading.
    /// A line that is not JSON surfaces as the parser’s own message, so it never matches a Codex sentence by accident.
    private func bridgeFailure(_ line: String) -> ProviderError? {
        do {
            _ = try CodexAppServerMapper.reading(from: JSONValue.parse(line), now: now)
            return nil
        } catch {
            return error as? ProviderError
        }
    }

    /// The reading the reply mapper returns for the CLI reply `line`.
    private func mapped(_ line: String) throws -> ProviderReading {
        try CodexAppServerMapper.reading(from: JSONValue.parse(line), now: now)
    }

    /// A session the usage endpoint rejects with 401, and a CLI whose conversation prints `lines`.
    private func bridgeParts(_ lines: [String]) -> TestParts {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 401, json: "{}")
        parts.processes.setTool("codex", at: cliURL)
        parts.processes.onConverse(tool: "codex") { _, _ in lines }
        return parts
    }

    // MARK: - Usage body: containers and windows of the wrong shape

    @Test func rateLimitOfTheWrongTypeIsUnavailable() {
        let shapes = [#""x""#, "42", "true", "[]", #"[{"primary_window":{"used_percent":5,"limit_window_seconds":18000}}]"#]
        for shape in shapes {
            #expect(failure(#"{"rate_limit":\#(shape)}"#) == .unavailable(noLimits), "rate_limit = \(shape)")
        }
    }

    @Test func windowOfTheWrongTypeIsSkippedAndTheOtherWindowStillCounts() throws {
        let weekly = #""secondary_window":{"used_percent":11,"limit_window_seconds":604800}"#
        for primary in [#""x""#, "42", "true", "[]", #"[{"used_percent":5}]"#, "null"] {
            let read = try reading(#"{"rate_limit":{"primary_window":\#(primary),\#(weekly)}}"#)
            #expect(read.windows.map(\.id) == ["weekly"], "primary_window = \(primary)")
        }
    }

    @Test func usedPercentThatIsNotANumberSkipsTheWindow() {
        let values = ["null", "true", "[5]", #"{"value":5}"#, #""lots""#, "\"\"", "1e400"]
        for value in values {
            #expect(
                failure(#"{"rate_limit":{"primary_window":{"used_percent":\#(value),"limit_window_seconds":18000}}}"#)
                    == .unavailable(noLimits),
                "used_percent = \(value)"
            )
        }
    }

    @Test func limitOfTheWrongTypeIsTreatedAsMissingAndTakesThePositionDefault() throws {
        for length in ["null", #""soon""#, "[18000]", "true", "{}"] {
            let body = #"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":\#(length)},"secondary_window":{"used_percent":6,"limit_window_seconds":\#(length)}}}"#
            let read = try reading(body)
            #expect(read.windows.map(\.id) == ["five_hour", "weekly"], "limit_window_seconds = \(length)")
        }
    }

    @Test func missingLengthDoesNotOverrideAStatedFiveHourWindow() throws {
        let body = #"{"rate_limit":{"primary_window":{"used_percent":10,"reset_at":1791751107},"secondary_window":{"used_percent":90,"limit_window_seconds":18000,"reset_at":1791751107}}}"#
        let read = try reading(body)
        #expect(read.windows.map(\.id) == ["five_hour"])
        #expect(read.windows.first?.usedFraction == 0.90)
    }

    @Test func resetAtOfTheWrongTypeFallsBackToTheRelativeReset() throws {
        for resetAt in ["true", "[]", "{}", #""never""#, "null"] {
            let body = #"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_at":\#(resetAt),"reset_after_seconds":60}}}"#
            let read = try reading(body)
            #expect(read.windows.first?.resetsAt == now.addingTimeInterval(60), "reset_at = \(resetAt)")
        }
    }

    @Test func unusableRelativeResetLeavesTheResetUnknown() throws {
        for relative in ["true", "[]", #""soon""#, "null"] {
            let body = #"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_after_seconds":\#(relative)}}}"#
            let read = try reading(body)
            #expect(read.windows.first?.resetsAt == nil, "reset_after_seconds = \(relative)")
        }
    }

    @Test func emptyContainersHaveNoLimits() {
        let bodies = [
            "{}",
            #"{"rate_limit":{}}"#,
            #"{"rate_limit":{"primary_window":{},"secondary_window":{}}}"#,
            #"{"rate_limit":{"primary_window":[],"secondary_window":[]}}"#,
        ]
        for body in bodies {
            #expect(failure(body) == .unavailable(noLimits), "body = \(body)")
        }
    }

    // MARK: - Usage body: numbers out of range

    @Test func numbersOutOfRangeAreClampedOrKeptWithoutTrapping() throws {
        let over = try reading(#"{"rate_limit":{"primary_window":{"used_percent":1e308,"limit_window_seconds":18000}}}"#)
        #expect(over.windows.first?.usedFraction == 1)

        let under = try reading(#"{"rate_limit":{"primary_window":{"used_percent":-1e308,"limit_window_seconds":18000}}}"#)
        #expect(under.windows.first?.usedFraction == 0)

        let longest = try reading(#"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":1e308}}}"#)
        #expect(longest.windows.first?.kind == .custom)
        #expect(longest.windows.first?.duration == 1e308)

        let relative = try reading(#"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_after_seconds":1e308}}}"#)
        #expect(relative.windows.first?.resetsAt == now.addingTimeInterval(1e308))

        let farFuture = try reading(#"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_at":1e308}}}"#)
        #expect(farFuture.windows.first?.resetsAt != nil)

        let infinite = try reading(#"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_at":1e400,"reset_after_seconds":60}}}"#)
        #expect(infinite.windows.first?.resetsAt == now.addingTimeInterval(60))
    }

    @Test func extremeLengthsAreCustomWindowsWithoutTrapping() {
        for length in [0.5, 1e300, Double.greatestFiniteMagnitude] {
            let window = CodexWindowClassifier.window(
                CodexWindowReport(usedPercent: 10, lengthSeconds: length, resetsAt: nil),
                defaultLength: 18_000,
                now: now
            )
            #expect(window.kind == .custom, "length = \(length)")
            #expect(window.id.hasPrefix("window_"), "length = \(length)")
            #expect(window.title.hasSuffix(" window"), "length = \(length)")
            #expect(window.duration == length, "length = \(length)")
        }
    }

    // MARK: - Usage body: metadata, facts and nulls

    @Test func metadataOfTheWrongTypeIsIgnored() throws {
        let body = #"{"plan_type":5,"email":["person@example.com"],"credits":"unlimited","rate_limit_reset_credits":"2","rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000}}}"#
        let read = try reading(body)
        #expect(read.windows.map(\.id) == ["five_hour"])
        #expect(read.planName == nil)
        #expect(read.accountLabel == nil)
        #expect(read.facts.isEmpty)
    }

    @Test func resetCountsAndCreditsOfUnexpectedShapesYieldNoFact() throws {
        let rateLimit = #""rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000}}"#
        let shapes = [
            #""rate_limit_reset_credits":{"available_count":1.5}"#,
            #""rate_limit_reset_credits":{"available_count":-3}"#,
            #""rate_limit_reset_credits":{"available_count":1e300}"#,
            #""rate_limit_reset_credits":{"available_count":[2]}"#,
            #""credits":{"unlimited":"true"}"#,
            #""credits":{"has_credits":1,"balance":"5"}"#,
            #""credits":[]"#,
        ]
        for shape in shapes {
            let read = try reading("{\(shape),\(rateLimit)}")
            #expect(read.facts.isEmpty, "shape = \(shape)")
        }
    }

    @Test func nullsAndUnknownFieldsDegradeOnlyTheirOwnValues() throws {
        let body = #"""
        {"plan_type":null,"email":null,"credits":null,"rate_limit_reset_credits":null,
         "unknown":{"deep":[1,{"value":null}],"flag":false},
         "rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_at":null,"reset_after_seconds":null,"surprise":true},
                       "secondary_window":null,"extra":[]}}
        """#
        let read = try reading(body)
        #expect(read.windows == [
            QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.05, duration: 18_000),
        ])
        #expect(read.planName == nil)
        #expect(read.accountLabel == nil)
        #expect(read.facts.isEmpty)
    }

    @Test func deeplyNestedUnknownValueWithinTheLimitIsIgnored() throws {
        let nested = String(repeating: "[", count: 100) + String(repeating: "]", count: 100)
        let body = #"{"unknown":\#(nested),"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000}}}"#
        let read = try reading(body)
        #expect(read.windows.map(\.id) == ["five_hour"])
    }

    @Test func bodiesThatAreNotASingleObjectAreUnreadable() {
        let bodies = ["null", "true", "\"text\"", "1", "", "   ", #"{"rate_limit":"#, #"{"rate_limit":{}} trailing"#, "\u{FEFF}{}"]
        for body in bodies {
            #expect(failure(body) == .invalidResponse(unreadable), "body = \(body)")
        }
    }

    // MARK: - CLI reply: containers, error members and line selection

    @Test func replyOfTheWrongTypeIsUnreadableOrHasNoLimits() {
        #expect(bridgeFailure(#"{"id":1,"result":null}"#) == .invalidResponse(unreadable))
        #expect(bridgeFailure(#"{"id":1,"result":[]}"#) == .invalidResponse(unreadable))
        for rateLimits in ["null", "[]", #""x""#, "42"] {
            #expect(
                bridgeFailure(#"{"id":1,"result":{"rateLimits":\#(rateLimits)}}"#) == .unavailable(noLimits),
                "rateLimits = \(rateLimits)"
            )
        }
    }

    @Test func replyErrorOfAnyNonNullShapeNeedsLogin() {
        for member in [#"{}"#, #""boom""#, "0", "[]"] {
            #expect(bridgeFailure(#"{"id":1,"error":\#(member)}"#) == .needsAuthentication(rejected), "error = \(member)")
        }
    }

    @Test func replyWindowsOfTheWrongTypeAreDroppedOrDefaulted() throws {
        let line = #"{"id":1,"result":{"rateLimits":{"primary":[],"secondary":{"usedPercent":11,"windowDurationMins":null,"resetsAt":true}}}}"#
        let read = try mapped(line)
        #expect(read.windows == [
            QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.11, duration: 604_800),
        ])
    }

    @Test func numericStringsInTheReplyAreReadAsNumbers() throws {
        let line = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":"22","windowDurationMins":"300","resetsAt":"1791751107"}}}}"#
        let read = try mapped(line)
        #expect(read.windows == [
            QuotaWindow(
                id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.22,
                resetsAt: Date(timeIntervalSince1970: 1_791_751_107), duration: 18_000
            ),
        ])
    }

    @Test func replyNumbersOutOfRangeAreClampedOrKept() throws {
        let over = try mapped(#"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":1e308,"windowDurationMins":300}}}}"#)
        #expect(over.windows.first?.usedFraction == 1)

        let longest = try mapped(#"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":1e300}}}}"#)
        #expect(longest.windows.first?.kind == .custom)
        #expect(longest.windows.first?.duration == 1e300 * 60)

        let far = try mapped(#"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":300,"resetsAt":1e400}}}}"#)
        #expect(far.windows.first?.resetsAt == nil)
    }

    @Test func linesThatAreNotAnObjectWithNumericIDOneAreNeverTheReply() {
        let lines = ["[1]", #""1""#, "1", "null", "true", "", "not json", #"{"id":1"#, #"[{"id":1}]"#]
        for line in lines {
            #expect(!CodexAppServerMapper.isReplyLine(line), "line = \(line)")
        }
        #expect(CodexAppServerMapper.reply(in: lines) == nil)
    }

    @Test func garbageLinesBeforeTheReplyDoNotHideIt() throws {
        let reply = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":300}}}}"#
        let found = try #require(CodexAppServerMapper.reply(in: ["Starting codex app-server", "{not json", "[]", reply]))
        #expect(found["result"]["rateLimits"]["primary"]["usedPercent"] == .number(5))
    }

    @Test func malformedBridgeConversationsEndWithTheDocumentedErrors() async {
        let truncated = bridgeParts([#"{"id":1,"result":{"rateLimits":{"primary":"#])
        let truncatedError = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: truncated.environment)
        }
        #expect(truncatedError as? ProviderError == .network("Codex did not answer in time."))

        let nullResult = bridgeParts([#"{"id":1,"result":null}"#])
        let nullError = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: nullResult.environment)
        }
        #expect(nullError as? ProviderError == .invalidResponse(unreadable))
    }

    // MARK: - Sign-in file

    @Test func authFileThatIsNotASingleObjectIsUnreadableWithoutARequest() async {
        let texts = ["", "   ", "null", "[]", #"{"tokens":"#, #"{"tokens":{"access_token":"FAKE-CODEX-ACCESS-TOKEN"}} trailing"#]
        for text in texts {
            let parts = TestEnvironment.make()
            CodexTestSupport.writeAuth(parts.files, text)
            let error = await CodexTestSupport.thrownError {
                try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
            }
            #expect(error as? ProviderError == .invalidResponse(unreadable), "auth.json = \(text)")
            #expect(parts.http.requests.isEmpty, "auth.json = \(text)")
        }
    }

    @Test func tokensOfTheWrongTypeAreSignedOutWithoutARequest() async {
        let texts = [
            #"{"tokens":"FAKE-CODEX-ACCESS-TOKEN"}"#,
            #"{"tokens":["FAKE-CODEX-ACCESS-TOKEN"]}"#,
            #"{"tokens":{"access_token":5}}"#,
            #"{"tokens":{"access_token":true}}"#,
            #"{"tokens":{"access_token":{"value":"FAKE-CODEX-ACCESS-TOKEN"}}}"#,
            #"{"tokens":null,"OPENAI_API_KEY":5}"#,
            #"{"tokens":{"access_token":""},"OPENAI_API_KEY":"   "}"#,
        ]
        for text in texts {
            let parts = TestEnvironment.make()
            CodexTestSupport.writeAuth(parts.files, text)
            let error = await CodexTestSupport.thrownError {
                try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
            }
            #expect(error as? ProviderError == .needsAuthentication(signedOut), "auth.json = \(text)")
            #expect(parts.http.requests.isEmpty, "auth.json = \(text)")
        }
    }

    @Test func accountIDOfTheWrongTypeIsLeftOutOfTheHeader() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, #"{"tokens":{"access_token":"FAKE-CODEX-ACCESS-TOKEN","account_id":12345}}"#)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: CodexFixtures.usage)

        _ = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)

        let request = try #require(parts.http.requests.first)
        #expect(request.headers["chatgpt-account-id"] == nil)
        #expect(request.headers["Authorization"] == "Bearer FAKE-CODEX-ACCESS-TOKEN")
    }

    @Test func surroundingWhitespaceIsTrimmedFromTheTokenAndTheAccountID() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(
            parts.files,
            #"{"tokens":{"access_token":"  FAKE-CODEX-ACCESS-TOKEN\n","account_id":" 00000000-1111-2222-3333-444444444444 "}}"#
        )
        CodexTestSupport.usageRoute(parts.http, status: 200, json: CodexFixtures.usage)

        _ = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)

        let request = try #require(parts.http.requests.first)
        #expect(request.headers["Authorization"] == "Bearer FAKE-CODEX-ACCESS-TOKEN")
        #expect(request.headers["chatgpt-account-id"] == "00000000-1111-2222-3333-444444444444")
    }
}
