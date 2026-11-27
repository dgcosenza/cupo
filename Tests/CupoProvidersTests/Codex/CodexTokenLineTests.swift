import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Which lines of a Codex rollout log carry a token sample, and what the sample holds. Every line is built by hand.
@Suite struct CodexTokenLineTests {
    private let reader = CodexTokenLog()
    /// The timestamp of the default line, 2026-10-11T15:50:00Z: 200 seconds before the reference instant.
    private let timestamp = TestEnvironment.referenceNow.addingTimeInterval(-200)

    private func sample(_ line: String) -> TokenSample? {
        reader.sample(fromLine: line)
    }

    @Test func theReaderReportsItsKind() {
        #expect(reader.kind == .codex)
    }

    // MARK: What a sample holds

    @Test func aTokenCountEventYieldsItsLastRequestWithTheCachedInputSplitOut() {
        // 2 000 input of which 500 cached leaves 1 500 fresh; the 300 output already include the reasoning tokens.
        let expected = TokenSample(
            timestamp: timestamp,
            tally: TokenTally(input: 1_500, output: 300, cacheRead: 500, cacheWrite: 0),
            id: "5900"
        )
        #expect(sample(CodexTokenLogTestSupport.tokenCountLine()) == expected)
    }

    @Test func cacheWritesAreReadWhenThePlanReportsThem() {
        let info = #"{"total_token_usage":{"total_tokens":900},"last_token_usage":{"input_tokens":400,"cached_input_tokens":0,"output_tokens":50,"cache_write_input_tokens":100}}"#
        let result = sample(CodexTokenLogTestSupport.tokenCountLine(info: info))
        #expect(result?.tally == TokenTally(input: 400, output: 50, cacheRead: 0, cacheWrite: 100))
        #expect(result?.id == "900")
    }

    @Test func cachedInputAboveTheInputCountNeverGoesBelowZero() {
        let info = #"{"total_token_usage":{"total_tokens":20},"last_token_usage":{"input_tokens":100,"cached_input_tokens":400,"output_tokens":10}}"#
        #expect(sample(CodexTokenLogTestSupport.tokenCountLine(info: info))?.tally
            == TokenTally(input: 0, output: 10, cacheRead: 400, cacheWrite: 0))
    }

    @Test func missingCountsCountAsZero() {
        let info = #"{"total_token_usage":{"total_tokens":42},"last_token_usage":{"output_tokens":42}}"#
        let result = sample(CodexTokenLogTestSupport.tokenCountLine(info: info))
        #expect(result?.tally == TokenTally(output: 42))
    }

    @Test func aRepeatedEventWithAnUnchangedTotalHasOneIdentifier() {
        let first = sample(CodexTokenLogTestSupport.tokenCountLine(timestamp: "2026-10-11T15:50:00Z"))
        let repeated = sample(CodexTokenLogTestSupport.tokenCountLine(timestamp: "2026-10-11T15:50:01Z"))
        #expect(first?.id == "5900")
        #expect(first?.id == repeated?.id)
    }

    @Test func aMissingRunningTotalLeavesTheIdentifierEmpty() {
        let info = #"{"last_token_usage":{"input_tokens":10}}"#
        let result = sample(CodexTokenLogTestSupport.tokenCountLine(info: info))
        #expect(result != nil)
        #expect(result?.id == nil)
    }

    @Test func implausibleCountsCountAsZero() {
        // 10^15 input tokens is beyond any request, so only the 5 output tokens count.
        let info = #"{"total_token_usage":{"total_tokens":5},"last_token_usage":{"input_tokens":1000000000000000,"output_tokens":5}}"#
        #expect(sample(CodexTokenLogTestSupport.tokenCountLine(info: info))?.tally == TokenTally(output: 5))
    }

    // MARK: Lines that carry no sample

    @Test func aNullInfoCarriesNoSample() {
        #expect(sample(CodexTokenLogTestSupport.tokenCountLine(info: "null")) == nil)
    }

    @Test func anInfoWithoutALastRequestCarriesNoSample() {
        let info = #"{"total_token_usage":{"total_tokens":900}}"#
        #expect(sample(CodexTokenLogTestSupport.tokenCountLine(info: info)) == nil)
    }

    @Test func aLastRequestWithoutAnyNumberCarriesNoSample() {
        let info = #"{"last_token_usage":{"input_tokens":"unknown"}}"#
        #expect(sample(CodexTokenLogTestSupport.tokenCountLine(info: info)) == nil)
    }

    @Test func anEventOfAnotherTypeCarriesNoSampleEvenWhenItMentionsTheMarker() {
        // The line passes the byte search, because the marker appears in its text, but its payload is not a count.
        let line = #"{"timestamp":"2026-10-11T15:50:00Z","type":"event_msg","payload":{"type":"agent_message","message":"token_count","info":{"last_token_usage":{"input_tokens":9}}}}"#
        #expect(sample(line) == nil)
    }

    @Test func aLineWithoutTheMarkerCarriesNoSample() {
        let line = #"{"timestamp":"2026-10-11T15:50:00Z","type":"event_msg","payload":{"type":"agent_message","message":"hello"}}"#
        #expect(sample(line) == nil)
    }

    @Test func aLineWhoseTokenCountTypeIsEscapedCarriesNoSampleEvenThoughItParses() {
        // The type decodes to `token_count`, but its text lacks the literal `"token_count"` that the byte search requires.
        let backslash = "\\"
        let line = CodexTokenLogTestSupport.tokenCountLine(payloadType: backslash + #"u0074oken_count"#)
        #expect(sample(line) == nil)
    }

    @Test func aLineWithoutATimestampCarriesNoSample() {
        #expect(sample(CodexTokenLogTestSupport.tokenCountLine(timestamp: nil)) == nil)
    }

    @Test func aTruncatedLineCarriesNoSample() {
        let line = #"{"timestamp":"2026-10-11T15:50:00Z","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":1}"#
        #expect(sample(line) == nil)
    }

    // MARK: Long lines

    @Test func aLongLineWithoutTheMarkerCarriesNoSample() {
        // A line of 8 MiB with no marker is rejected without reading a sample from it. The outcome is what is asserted;
        // how long the rejection takes is not, because a wall-clock bound would fail on a loaded machine.
        let line = String(repeating: "x", count: 8 * 1024 * 1024)
        #expect(sample(line) == nil)
    }
}
