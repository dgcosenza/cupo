import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Which lines of a Claude Code session log carry a token sample, and what the sample holds. Every line is built by hand.
@Suite struct ClaudeCodeTokenLineTests {
    private let reader = ClaudeCodeTokenLog()
    /// The timestamp of the default line, 2026-10-11T15:50:00Z: 200 seconds before the reference instant.
    private let timestamp = TestEnvironment.referenceNow.addingTimeInterval(-200)

    private func sample(_ line: String) -> TokenSample? {
        reader.sample(fromLine: line)
    }

    @Test func theReaderReportsItsKind() {
        #expect(reader.kind == .claudeCode)
    }

    // MARK: What a sample holds

    @Test func anAssistantLineYieldsItsCountsTimestampAndMessageIdentifier() {
        let expected = TokenSample(
            timestamp: timestamp,
            tally: TokenTally(input: 1_200, output: 250, cacheRead: 4_500, cacheWrite: 300),
            id: "msg_TEST0000000000000001"
        )
        #expect(sample(ClaudeCodeTokenLogTestSupport.line()) == expected)
    }

    @Test func aFractionalSecondTimestampKeepsItsFraction() throws {
        let result = try #require(sample(ClaudeCodeTokenLogTestSupport.line(timestamp: "2026-10-11T15:50:00.250Z")))
        #expect(abs(result.timestamp.timeIntervalSince(timestamp) - 0.25) < 0.0005)
    }

    @Test func aTimestampWithAnOffsetIsReadAsUTC() {
        let result = sample(ClaudeCodeTokenLogTestSupport.line(timestamp: "2026-10-11T17:50:00+02:00"))
        #expect(result?.timestamp == timestamp)
    }

    @Test func aMissingCountCountsAsZero() {
        let result = sample(ClaudeCodeTokenLogTestSupport.line(usage: #"{"output_tokens":42}"#))
        #expect(result?.tally == TokenTally(output: 42))
    }

    @Test func fractionalNegativeAndImplausibleCountsCountAsZero() {
        // 1.5 is not a whole number, -5 is negative and 10^15 is beyond any request; only the 7 cache writes count.
        let usage = #"{"input_tokens":1.5,"output_tokens":-5,"cache_read_input_tokens":1000000000000000,"cache_creation_input_tokens":7}"#
        #expect(sample(ClaudeCodeTokenLogTestSupport.line(usage: usage))?.tally == TokenTally(cacheWrite: 7))
    }

    @Test func aLineWithoutAMessageIdentifierIsCountedWithoutOne() {
        let result = sample(ClaudeCodeTokenLogTestSupport.line(messageID: nil))
        #expect(result != nil)
        #expect(result?.id == nil)
    }

    @Test func aBlankMessageIdentifierCountsAsNone() {
        let result = sample(ClaudeCodeTokenLogTestSupport.line(messageID: "   "))
        #expect(result != nil)
        #expect(result?.id == nil)
    }

    @Test func aMessageRepeatedOnSeveralLinesHasOneIdentifier() {
        let first = sample(ClaudeCodeTokenLogTestSupport.line(timestamp: "2026-10-11T15:50:00Z"))
        let repeated = sample(ClaudeCodeTokenLogTestSupport.line(timestamp: "2026-10-11T15:50:01Z"))
        #expect(first?.id == "msg_TEST0000000000000001")
        #expect(first?.id == repeated?.id)
    }

    // MARK: Lines that carry no sample

    @Test func aLineWithoutTheUsageMemberCarriesNoSample() {
        let line = ClaudeCodeTokenLogTestSupport.line().replacingOccurrences(of: #""usage""#, with: #""tokens""#)
        #expect(sample(line) == nil)
    }

    @Test func aLineOfAnotherTypeCarriesNoSample() {
        #expect(sample(ClaudeCodeTokenLogTestSupport.line(type: "user")) == nil)
    }

    @Test func aNestedAssistantMarkerDoesNotCountWhenTheTopLevelTypeIsNotAssistant() {
        // The line passes the byte search, because the marker appears inside it, but its own type is "user".
        let line = #"{"type":"user","timestamp":"2026-10-11T15:50:00Z","message":{"id":"msg_TEST0000000000000002","usage":{"input_tokens":5},"quoted":{"type":"assistant"}}}"#
        #expect(sample(line) == nil)
    }

    @Test func aLineWithoutATimestampCarriesNoSample() {
        #expect(sample(ClaudeCodeTokenLogTestSupport.line(timestamp: nil)) == nil)
    }

    @Test func aTimestampWithoutAnOffsetCarriesNoSample() {
        #expect(sample(ClaudeCodeTokenLogTestSupport.line(timestamp: "2026-10-11T15:50:00")) == nil)
    }

    @Test func aUsageWithoutAnyNumberCarriesNoSample() {
        let usage = #"{"input_tokens":"many","output_tokens":null}"#
        #expect(sample(ClaudeCodeTokenLogTestSupport.line(usage: usage)) == nil)
    }

    @Test func aTruncatedLineCarriesNoSample() {
        let line = #"{"type":"assistant","timestamp":"2026-10-11T15:50:00Z","message":{"usage":{"input_tokens":1}"#
        #expect(sample(line) == nil)
    }

    @Test func anEmptyLineCarriesNoSample() {
        #expect(sample("") == nil)
    }

    // MARK: The byte search

    @Test func aLineWithoutTheCompactAssistantMarkerCarriesNoSampleEvenThoughItParses() {
        // Valid JSON with a timestamp, an identifier and a usage, but a space after the colon: the byte search for
        // `"type":"assistant"` rejects it before anything is parsed.
        let line = #"{"type": "assistant","timestamp":"2026-10-11T15:50:00Z","message":{"id":"msg_TEST0000000000000003","usage":{"input_tokens":5}}}"#
        #expect(sample(line) == nil)
    }

    @Test func aLineWhoseUsageKeyIsEscapedCarriesNoSampleEvenThoughItParses() {
        // The key decodes to `usage`, but its text lacks the literal `"usage"` that the byte search requires.
        let backslash = "\\"
        let line = ClaudeCodeTokenLogTestSupport.line()
            .replacingOccurrences(of: #""usage""#, with: "\"" + backslash + "u0075sage\"")
        #expect(sample(line) == nil)
    }

    // MARK: Long lines

    @Test func aLongLineWithoutTheMarkersCarriesNoSample() {
        // The outcome is asserted, not the duration: a wall-clock bound would fail on a loaded machine.
        let line = String(repeating: "x", count: 8 * 1024 * 1024)
        #expect(sample(line) == nil)
    }

    @Test func aLongLineWithOnlyOneOfTheMarkersCarriesNoSample() {
        let line = String(repeating: "x", count: 8 * 1024 * 1024) + #""usage":{}"#
        #expect(sample(line) == nil)
    }
}
