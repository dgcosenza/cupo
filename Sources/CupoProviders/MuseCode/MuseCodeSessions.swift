import Foundation
import CupoCore

/// Aggregates token usage from local Meta Muse Code session logs (`~/.local/share/muse/sessions/`).
enum MuseCodeSessions {
    private static let maximumFiles = 200
    private static let maximumFileBytes: UInt64 = 16 * 1024 * 1024
    private static let modelDisplayLimit = 3

    struct Summary: Equatable, Sendable {
        var fiveHoursTokens: Int = 0
        var todayTokens: Int = 0
        var weekTokens: Int = 0
        var weekReasoningTokens: Int = 0
        var modelTokens: [String: Int] = [:]
        var latestTimestamp: Date?
        var entryCount: Int = 0
    }

    /// Quick offline check for whether any `.json` or `.jsonl` session files exist in standard session dirs.
    static func hasSessionFiles(in environment: ProviderEnvironment) -> Bool {
        !sessionFiles(for: nil, in: environment).isEmpty
    }

    /// Reads local JSON/JSONL session logs and turns them into 5h / today / weekly token facts.
    /// Returns `nil` when no readable session records exist.
    static func readFallback(for account: AgentAccount, in environment: ProviderEnvironment) -> ProviderReading? {
        let files = sessionFiles(for: account, in: environment)
        guard !files.isEmpty else { return nil }

        let now = environment.now()
        let summary = aggregate(files: files, now: now, filesAccess: environment.files)
        guard summary.entryCount > 0 else { return nil }

        var facts: [UsageFact] = [
            UsageFact(label: MuseCodeMessages.lastFiveHoursLabel, value: MuseCodeMessages.tokenCount(TokenFormatter.string(summary.fiveHoursTokens))),
            UsageFact(label: MuseCodeMessages.todayLabel, value: MuseCodeMessages.tokenCount(TokenFormatter.string(summary.todayTokens))),
            UsageFact(label: MuseCodeMessages.thisWeekLabel, value: MuseCodeMessages.tokenCount(TokenFormatter.string(summary.weekTokens))),
        ]
        if summary.weekReasoningTokens > 0 {
            facts.append(UsageFact(
                label: MuseCodeMessages.reasoningTokensLabel,
                value: MuseCodeMessages.tokenCount(TokenFormatter.string(summary.weekReasoningTokens))
            ))
        }
        let topModels = summary.modelTokens
            .sorted { lhs, rhs in
                lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key < rhs.key
            }
            .prefix(modelDisplayLimit)
            .map(\.key)
        if !topModels.isEmpty {
            facts.append(UsageFact(label: MuseCodeMessages.modelsLabel, value: topModels.joined(separator: ", ")))
        }

        return ProviderReading(
            windows: [],
            planName: MuseCodeTier.normalize(account.setting(ProviderSettingKey.planName)),
            accountLabel: nil,
            facts: facts,
            source: .localCache,
            dataAsOf: summary.latestTimestamp
        )
    }

    /// Lists `.json` and `.jsonl` files across candidate session directories (up to 1 subdirectory deep).
    static func sessionFiles(for account: AgentAccount?, in environment: ProviderEnvironment) -> [URL] {
        var collected: [URL] = []
        var seen = Set<String>()
        for dir in MuseCodeCredentials.sessionDirectories(for: account, in: environment) {
            guard let children = try? environment.files.contentsOfDirectory(at: dir) else { continue }
            for child in children {
                let ext = child.pathExtension.lowercased()
                if ext == "json" || ext == "jsonl" {
                    let key = child.standardizedFileURL.path
                    if seen.insert(key).inserted {
                        collected.append(child)
                    }
                } else if let nested = try? environment.files.contentsOfDirectory(at: child) {
                    for item in nested {
                        let nestedExt = item.pathExtension.lowercased()
                        if nestedExt == "json" || nestedExt == "jsonl" {
                            let key = item.standardizedFileURL.path
                            if seen.insert(key).inserted {
                                collected.append(item)
                            }
                        }
                    }
                }
                if collected.count >= maximumFiles {
                    return collected
                }
            }
        }
        return collected
    }

    static func aggregate(files: [URL], now: Date, filesAccess: any FileAccess) -> Summary {
        let fiveHourStart = now.addingTimeInterval(-5 * 3_600)
        let todayStart = startOfUTCDay(for: now)
        let weekStart = now.addingTimeInterval(-7 * 86_400)

        var summary = Summary()
        for file in files.prefix(maximumFiles) {
            if let size = filesAccess.fileSize(of: file), size > maximumFileBytes {
                continue
            }
            guard let data = try? filesAccess.contents(of: file) else { continue }
            let fileMtime = filesAccess.modificationDate(of: file)
            let isJSONL = file.pathExtension.lowercased() == "jsonl"
            let records = parseRecords(from: data, isJSONL: isJSONL, fallbackDate: fileMtime)
            for record in records {
                summary.entryCount += 1
                let stamp = record.timestamp ?? fileMtime ?? now
                if let latest = summary.latestTimestamp {
                    if stamp > latest { summary.latestTimestamp = stamp }
                } else {
                    summary.latestTimestamp = stamp
                }
                guard stamp <= now.addingTimeInterval(60) else { continue }
                if stamp >= fiveHourStart {
                    summary.fiveHoursTokens += record.totalTokens
                }
                if stamp >= todayStart {
                    summary.todayTokens += record.totalTokens
                }
                if stamp >= weekStart {
                    summary.weekTokens += record.totalTokens
                    summary.weekReasoningTokens += record.reasoningTokens
                    if let model = record.model {
                        summary.modelTokens[model, default: 0] += record.totalTokens
                    }
                }
            }
        }
        return summary
    }

    private struct TokenRecord {
        let timestamp: Date?
        let totalTokens: Int
        let reasoningTokens: Int
        let model: String?
    }

    private static func parseRecords(from data: Data, isJSONL: Bool, fallbackDate: Date?) -> [TokenRecord] {
        var out: [TokenRecord] = []
        if isJSONL {
            let text = String(decoding: data, as: UTF8.self)
            for rawLine in text.split(whereSeparator: \.isNewline) {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty, let value = try? JSONValue.parse(line) else { continue }
                extractRecords(from: value, parentModel: nil, parentDate: fallbackDate, into: &out)
            }
            return out
        }

        if let root = try? JSONValue.parse(data) {
            extractRecords(from: root, parentModel: nil, parentDate: fallbackDate, into: &out)
            if !out.isEmpty { return out }
        }

        // Fall back to line-delimited JSON if a .json file actually holds JSONL.
        let text = String(decoding: data, as: UTF8.self)
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, let value = try? JSONValue.parse(line) else { continue }
            extractRecords(from: value, parentModel: nil, parentDate: fallbackDate, into: &out)
        }
        return out
    }

    private static func extractRecords(
        from value: JSONValue,
        parentModel: String?,
        parentDate: Date?,
        into out: inout [TokenRecord]
    ) {
        if let array = value.arrayValue {
            for item in array {
                extractRecords(from: item, parentModel: parentModel, parentDate: parentDate, into: &out)
            }
            return
        }
        guard value.objectValue != nil else { return }

        let model = value["model"].nonBlankText
            ?? value["model_id"].nonBlankText
            ?? value["modelId"].nonBlankText
            ?? parentModel
        let timestamp = extractTimestamp(from: value) ?? parentDate

        if let record = recordFromUsage(value["usage"], model: model, timestamp: timestamp) {
            out.append(record)
        } else if value["usage"].isNull, let direct = recordFromUsage(value, model: model, timestamp: timestamp) {
            out.append(direct)
        }

        for listKey in ["messages", "turns", "events", "entries", "items"] {
            if let children = value[listKey].arrayValue {
                for child in children {
                    extractRecords(from: child, parentModel: model, parentDate: timestamp, into: &out)
                }
            }
        }
    }

    private static func recordFromUsage(_ usage: JSONValue, model: String?, timestamp: Date?) -> TokenRecord? {
        guard usage.objectValue != nil else { return nil }
        let prompt = nonNegativeInt(usage["prompt_tokens"].intValue ?? usage["input_tokens"].intValue)
        let completion = nonNegativeInt(usage["completion_tokens"].intValue ?? usage["output_tokens"].intValue)
        let directReasoning = nonNegativeInt(usage["reasoning_tokens"].intValue ?? usage["thinking_tokens"].intValue)
        let nestedReasoning = nonNegativeInt(
            usage["completion_tokens_details"]["reasoning_tokens"].intValue
                ?? usage["output_tokens_details"]["reasoning_tokens"].intValue
        )

        let hasAnyField = usage["prompt_tokens"].intValue != nil
            || usage["input_tokens"].intValue != nil
            || usage["completion_tokens"].intValue != nil
            || usage["output_tokens"].intValue != nil
            || usage["reasoning_tokens"].intValue != nil
            || usage["thinking_tokens"].intValue != nil
            || usage["total_tokens"].intValue != nil
        guard hasAnyField else { return nil }

        let reasoning = directReasoning > 0 ? directReasoning : nestedReasoning
        // Top-level `reasoning_tokens` is summed alongside prompt & completion tokens;
        // nested `completion_tokens_details.reasoning_tokens` is already included in `completion_tokens`.
        let computed = prompt + completion + directReasoning
        let total = computed > 0 ? computed : nonNegativeInt(usage["total_tokens"].intValue)
        guard total > 0 else { return nil }

        return TokenRecord(timestamp: timestamp, totalTokens: total, reasoningTokens: reasoning, model: model)
    }

    private static func extractTimestamp(from value: JSONValue) -> Date? {
        for key in ["timestamp", "created_at", "createdAt", "time", "date", "updated_at"] {
            if let parsed = FlexibleDateParser.date(from: value[key]) {
                return parsed
            }
        }
        return nil
    }

    private static func nonNegativeInt(_ value: Int?) -> Int {
        guard let value, value > 0 else { return 0 }
        return value
    }

    private static func startOfUTCDay(for date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar.startOfDay(for: date)
    }
}
