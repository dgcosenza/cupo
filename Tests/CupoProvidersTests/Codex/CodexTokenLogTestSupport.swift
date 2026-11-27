import Foundation
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Shared setup for the Codex token-log tests: the Codex home, and `token_count` lines built by hand. The numbers and
/// the timestamps are invented; no line comes from a real session.
enum CodexTokenLogTestSupport {
    /// The default Codex home in the fake home, `/Users/tester/.codex`.
    static let home = "/Users/tester/.codex"

    /// The usage of the default event: a running total of 5 900 tokens, and a last request of 2 300 tokens made of
    /// 2 000 input (500 of them cached), 300 output and 100 reasoning tokens inside the output.
    static let defaultInfo = #"{"total_token_usage":{"input_tokens":5000,"cached_input_tokens":1000,"output_tokens":700,"reasoning_output_tokens":200,"total_tokens":5900},"last_token_usage":{"input_tokens":2000,"cached_input_tokens":500,"output_tokens":300,"reasoning_output_tokens":100,"total_tokens":2300},"model_context_window":258400}"#

    /// Stores an empty file at the absolute `path`, last modified at `modified`.
    static func writeFile(_ files: InMemoryFileAccess, _ path: String, modified: Date) {
        files.setFile(URL(fileURLWithPath: path), "", modified: modified)
    }

    /// One line of a rollout log: a timestamp, an event and its payload. `info` is the text of the payload's `info`
    /// member, so tests can pass `null` or a partial object.
    static func tokenCountLine(
        timestamp: String? = "2026-10-11T15:50:00Z",
        payloadType: String = "token_count",
        info: String = defaultInfo
    ) -> String {
        var members = [#""type":"event_msg""#, #""payload":{"type":"\#(payloadType)","info":\#(info),"rate_limits":null}"#]
        if let timestamp {
            members.insert(#""timestamp":"\#(timestamp)""#, at: 0)
        }
        return "{\(members.joined(separator: ","))}"
    }
}
