import Foundation

/// The statements Cupo sends to OpenCode's database. Their only variable parts are integers computed from the clock.
enum OpenCodeQuery {
    /// The statement for a current database, whose `session_message` table types its rows. It returns one row with, for
    /// each period, the tokens, the input, output, cache read and cache write tokens, the cost and the message count of
    /// the assistant messages, and `models_week`: the models of this week with their tokens, as a JSON array. A row
    /// whose JSON is malformed is left out.
    static func sql(for periods: OpenCodePeriods) -> String {
        statement(
            for: periods,
            source: Source(
                table: "session_message",
                role: "type",
                assistant: "type = 'assistant'",
                provider: "'$.model.providerID'",
                model: "'$.model.id'"
            )
        )
    }

    /// The statement for a legacy database, whose `message` table holds the role and the model in its JSON data. It is
    /// sent when the current statement fails, which is how a database without `session_message` is read.
    static func legacySQL(for periods: OpenCodePeriods) -> String {
        statement(
            for: periods,
            source: Source(
                table: "message",
                role: "json_extract(data, '$.role')",
                assistant: "json_extract(data, '$.role') = 'assistant'",
                provider: "'$.providerID'",
                model: "'$.modelID'"
            )
        )
    }

    /// The table, the role expression and the model paths of one generation of the database.
    private struct Source {
        /// The table that holds the messages.
        let table: String
        /// The expression that yields a row's role.
        let role: String
        /// The condition that selects an assistant row.
        let assistant: String
        /// The JSON path of the provider identifier.
        let provider: String
        /// The JSON path of the model identifier.
        let model: String
    }

    /// The one statement of `source` for `periods`.
    private static func statement(for periods: OpenCodePeriods, source: Source) -> String {
        let columns = [
            periodColumns(suffix: "5h", since: OpenCodePeriods.milliseconds(periods.fiveHoursStart)),
            periodColumns(suffix: "today", since: OpenCodePeriods.milliseconds(periods.dayStart)),
            periodColumns(suffix: "week", since: OpenCodePeriods.milliseconds(periods.weekStart)),
        ].flatMap { $0 }
        return """
        SELECT \(columns.joined(separator: ",\n  ")),
          \(openRouterTodayColumn(for: periods)),
          \(modelsColumn(since: OpenCodePeriods.milliseconds(periods.weekStart), source: source)) AS models_week
        FROM (
          SELECT time_created AS created,
            \(source.role) AS role,
            json_extract(data, \(source.provider)) AS provider,
            COALESCE(json_extract(data, '$.tokens.input'), 0) AS input_tokens,
            COALESCE(json_extract(data, '$.tokens.output'), 0) AS output_tokens,
            COALESCE(json_extract(data, '$.tokens.cache.read'), 0) AS cache_read_tokens,
            COALESCE(json_extract(data, '$.tokens.cache.write'), 0) AS cache_write_tokens,
            COALESCE(json_extract(data, '$.cost'), 0) AS cost_usd
          FROM \(source.table)
          WHERE time_created >= \(periods.earliestMilliseconds) AND json_valid(data)
        )
        """
    }

    /// The `openrouter_today` column: the assistant messages of today that an OpenRouter model served. Zero when there
    /// are none, which leaves the OpenRouter windows out of the reading.
    private static func openRouterTodayColumn(for periods: OpenCodePeriods) -> String {
        "COUNT(CASE WHEN role = 'assistant' AND created >= \(OpenCodePeriods.milliseconds(periods.dayStart)) AND provider = 'openrouter' THEN 1 END) AS openrouter_today"
    }

    /// The `models_week` column: the assistant rows of the week, grouped by model into an array of `{provider, id, tokens}`.
    private static func modelsColumn(since start: Int64, source: Source) -> String {
        """
        (
          SELECT json_group_array(json_object('provider', provider, 'id', id, 'tokens', tokens))
          FROM (
            SELECT json_extract(data, \(source.provider)) AS provider,
              json_extract(data, \(source.model)) AS id,
              SUM(COALESCE(json_extract(data, '$.tokens.input'), 0)
                + COALESCE(json_extract(data, '$.tokens.output'), 0)
                + COALESCE(json_extract(data, '$.tokens.cache.read'), 0)
                + COALESCE(json_extract(data, '$.tokens.cache.write'), 0)) AS tokens
            FROM \(source.table)
            WHERE json_valid(data) AND \(source.assistant) AND time_created >= \(start)
              AND json_extract(data, \(source.model)) IS NOT NULL
            GROUP BY json_extract(data, \(source.provider)), json_extract(data, \(source.model))
          )
        )
        """
    }

    /// The seven columns of one period, named as the reading expects them: `tokens_5h`, `input_5h` and so on.
    private static func periodColumns(suffix: String, since start: Int64) -> [String] {
        let when = "CASE WHEN role = 'assistant' AND created >= \(start) THEN"
        return [
            "COALESCE(SUM(\(when) input_tokens + output_tokens + cache_read_tokens + cache_write_tokens END), 0) AS tokens_\(suffix)",
            "COALESCE(SUM(\(when) input_tokens END), 0) AS input_\(suffix)",
            "COALESCE(SUM(\(when) output_tokens END), 0) AS output_\(suffix)",
            "COALESCE(SUM(\(when) cache_read_tokens END), 0) AS cache_read_\(suffix)",
            "COALESCE(SUM(\(when) cache_write_tokens END), 0) AS cache_write_\(suffix)",
            "COALESCE(SUM(\(when) cost_usd END), 0) AS cost_\(suffix)",
            "COUNT(CASE WHEN role = 'assistant' AND created >= \(start) THEN 1 END) AS messages_\(suffix)",
        ]
    }
}
