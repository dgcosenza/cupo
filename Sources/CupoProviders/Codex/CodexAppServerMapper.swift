import Foundation
import CupoCore

/// The `app-server` protocol of the Codex CLI: the conversation Cupo sends, the reply it waits for, and its mapping.
enum CodexAppServerMapper {
    /// The three lines written to the CLI’s stdin, exactly as the specification gives them.
    static let requestLines: [String] = [
        #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"clientInfo":{"name":"cupo","title":"Cupo","version":"1.0"}}}"#,
        #"{"jsonrpc":"2.0","method":"initialized"}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"account/rateLimits/read"}"#,
    ]

    /// `true` for the line that answers request 1, the only line the bridge waits for.
    static func isReplyLine(_ line: String) -> Bool {
        guard let message = try? JSONValue.parse(line) else { return false }
        return isReply(message)
    }

    /// The parsed line that answers request 1, or `nil` when no line does. Every line is searched rather than only the
    /// last one, because a conversation that timed out ends with whichever notification arrived last.
    static func reply(in lines: [String]) -> JSONValue? {
        lines.lazy
            .compactMap { try? JSONValue.parse($0) }
            .first(where: isReply)
    }

    /// Maps the reply to request 1. A non-null `error` member means the CLI could not report its limits. `now` decides
    /// whether a window that has not started carries a reset time (see `CodexWindowClassifier.hasNotStarted`).
    static func reading(from reply: JSONValue, now: Date) throws -> ProviderReading {
        if !reply["error"].isNull {
            throw ProviderError.needsAuthentication(CodexMessage.bridgeRejected)
        }
        let result = reply["result"]
        guard result.objectValue != nil else {
            throw ProviderError.invalidResponse(CodexMessage.unreadable)
        }
        let limits = result["rateLimits"]
        let windows = CodexWindowClassifier.windows(
            primary: report(limits["primary"]),
            secondary: report(limits["secondary"]),
            now: now
        )
        guard !windows.isEmpty else {
            throw ProviderError.unavailable(CodexMessage.noLimits)
        }
        var facts: [UsageFact] = []
        if let resets = CodexMappingSupport.resetsAvailableFact(result["rateLimitResetCredits"]["availableCount"]) {
            facts.append(resets)
        }
        return ProviderReading(
            windows: windows,
            planName: CodexMappingSupport.planName(limits["planType"]),
            facts: facts,
            source: .cliBridge
        )
    }

    /// `true` when the message carries the numeric id 1. A string id `"1"` is not a match.
    private static func isReply(_ message: JSONValue) -> Bool {
        if case .number(let id) = message["id"], id == 1 {
            return true
        }
        return false
    }

    /// A window with a numeric `usedPercent`. The CLI gives the length in minutes and the reset as Unix seconds.
    private static func report(_ window: JSONValue) -> CodexWindowReport? {
        guard let usedPercent = window["usedPercent"].doubleValue else { return nil }
        return CodexWindowReport(
            usedPercent: usedPercent,
            lengthSeconds: seconds(fromMinutes: window["windowDurationMins"]),
            resetsAt: CodexMappingSupport.resetDate(window["resetsAt"])
        )
    }

    private static func seconds(fromMinutes value: JSONValue) -> Double? {
        guard let minutes = CodexMappingSupport.positiveNumber(value) else { return nil }
        let seconds = minutes * 60
        return seconds.isFinite ? seconds : nil
    }
}
