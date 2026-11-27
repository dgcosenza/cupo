import Foundation
import CupoCore

/// Finds the `/usage` document in the CLI’s output, or the failure that the output stands for. Pure: no I/O.
enum AntigravityOutputParser {
    /// Phrases that mean Antigravity is signed out. They are matched case-insensitively in stdout or stderr.
    private static let signInPhrases = ["not logged in", "sign in", "login"]

    /// The `/usage` document of a finished run. Throws the failure the output describes when the run did not produce a successful answer.
    static func usageDocument(from output: ProcessOutput) throws -> JSONValue {
        guard output.exitCode == 0,
              let document = jsonObject(in: output.stdoutString),
              document["status"].stringValue == "SUCCESS",
              document["command"]["data"]["groups"].arrayValue != nil else {
            throw failure(for: output)
        }
        return document
    }

    /// The JSON object that runs from the first `{` to the last `}` of `text`, so text before or after it is tolerated. `nil` when that span is not one object.
    private static func jsonObject(in text: String) -> JSONValue? {
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close else {
            return nil
        }
        return try? JSONValue.parse(String(text[open...close]))
    }

    /// Sign-in trouble when the output names it. Any other unsuccessful run is an answer Cupo cannot read.
    private static func failure(for output: ProcessOutput) -> ProviderError {
        let combined = (output.stdoutString + "\n" + String(decoding: output.stderr, as: UTF8.self)).lowercased()
        if signInPhrases.contains(where: { combined.contains($0) }) {
            return .needsAuthentication(AntigravityMessages.signedOut)
        }
        return .invalidResponse(AntigravityMessages.unreadable)
    }
}
