import Foundation
import CupoCore

/// The tokens and the cost that OpenCode recorded in one period.
struct OpenCodeSpan: Equatable {
    /// Input, output and cache tokens of the assistant messages. Reasoning tokens are part of the output tokens.
    var tokens: Int
    /// The cost the messages record, in dollars.
    var cost: Double

    /// No usage.
    static let zero = OpenCodeSpan(tokens: 0, cost: 0)
}

/// The usage of one model in this week.
struct OpenCodeModelUse: Equatable {
    /// The provider that served the model, when the row names one, such as `opencode` or `openrouter`.
    var providerID: String?
    /// The model's identifier, such as `deepseek-v4.1-flash-free`.
    var modelID: String
    /// The tokens the model served this week: input, output, cache read and cache write.
    var tokens: Int
}

/// The usage of the three periods Cupo reports: the last five hours, today and this week.
struct OpenCodeTotals: Equatable {
    var fiveHours: OpenCodeSpan
    var today: OpenCodeSpan
    var week: OpenCodeSpan
    /// The models used this week, heaviest first. Empty when the database holds no model figures.
    var models: [OpenCodeModelUse]
    /// Whether an OpenRouter model served a message today. The allowance windows of a saved OpenRouter key are only
    /// part of the reading when it did.
    var usedOpenRouterToday: Bool

    /// No usage in any period.
    static let zero = OpenCodeTotals(fiveHours: .zero, today: .zero, week: .zero, models: [], usedOpenRouterToday: false)

    /// Reads the answer of the usage statement. An answer with no row, `[]` or no output at all, is zero usage. One row is
    /// read by its columns. Anything else is unreadable, which is a `ProviderError.invalidResponse`.
    static func read(sqliteOutput output: Data) throws -> OpenCodeTotals {
        let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .zero }
        guard let rows = try? JSONValue.parse(text).arrayValue, rows.count <= 1 else {
            throw ProviderError.invalidResponse(OpenCodeMessages.databaseUnreadable)
        }
        guard let row = rows.first else { return .zero }
        return try OpenCodeTotals(
            fiveHours: span(in: row, suffix: "5h"),
            today: span(in: row, suffix: "today"),
            week: span(in: row, suffix: "week"),
            models: models(in: row),
            usedOpenRouterToday: usedOpenRouterToday(in: row)
        )
    }

    /// The `openrouter_today` column: `true` when it counts at least one assistant message that an OpenRouter model
    /// served today. A missing or non-numeric column is unreadable.
    private static func usedOpenRouterToday(in row: JSONValue) throws -> Bool {
        guard let count = wholeTokens(row["openrouter_today"]) else {
            throw ProviderError.invalidResponse(OpenCodeMessages.databaseUnreadable)
        }
        return count > 0
    }

    /// The span named by the columns `tokens_<suffix>` and `cost_<suffix>`. A missing or non-numeric column is unreadable.
    private static func span(in row: JSONValue, suffix: String) throws -> OpenCodeSpan {
        guard let tokens = wholeTokens(row["tokens_\(suffix)"]), let cost = row["cost_\(suffix)"].doubleValue, cost >= 0 else {
            throw ProviderError.invalidResponse(OpenCodeMessages.databaseUnreadable)
        }
        return OpenCodeSpan(tokens: tokens, cost: cost)
    }

    /// The models named by the `models_week` column: an array of objects with a provider, an identifier and a token
    /// count, ordered heaviest first and by identifier when two counts are equal. sqlite3 quotes a text column in its
    /// JSON output, so the array usually arrives as a string that holds it. A missing or malformed column is unreadable.
    private static func models(in row: JSONValue) throws -> [OpenCodeModelUse] {
        let column = row["models_week"]
        let entries = column.arrayValue ?? column.stringValue.flatMap { try? JSONValue.parse(Data($0.utf8)).arrayValue }
        guard let entries else {
            throw ProviderError.invalidResponse(OpenCodeMessages.databaseUnreadable)
        }
        let uses = try entries.map { entry -> OpenCodeModelUse in
            guard let modelID = entry["id"].nonBlankText, let tokens = wholeTokens(entry["tokens"]) else {
                throw ProviderError.invalidResponse(OpenCodeMessages.databaseUnreadable)
            }
            return OpenCodeModelUse(providerID: entry["provider"].nonBlankText, modelID: modelID, tokens: tokens)
        }
        return uses.sorted {
            $0.tokens != $1.tokens ? $0.tokens > $1.tokens : $0.modelID < $1.modelID
        }
    }

    /// A non-negative whole number of tokens, or `nil`. A value outside the range of `Int` is `nil`, so it cannot trap.
    private static func wholeTokens(_ value: JSONValue) -> Int? {
        guard let number = value.doubleValue, number >= 0 else { return nil }
        return Int(exactly: number.rounded())
    }
}
