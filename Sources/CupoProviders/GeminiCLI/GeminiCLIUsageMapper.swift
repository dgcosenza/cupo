import Foundation
import CupoCore

/// Pure mapping of the Code Assist payloads to the plan, the project and the quota windows. No I/O.
enum GeminiCLIUsageMapper {
    /// A bucket whose reset falls at most this many seconds after `now` is a daily window.
    static let dailyHorizon: TimeInterval = 26 * 3_600
    static let dailyDuration: TimeInterval = StandardWindow.daily.duration

    /// The plan name and the Cloud project of a `loadCodeAssist` payload.
    /// Throws `unavailable` when the account has no current tier or no project.
    static func account(fromLoad payload: JSONValue) throws -> (planName: String?, project: String) {
        let currentTier = payload["currentTier"]
        guard currentTier.objectValue != nil else {
            throw ProviderError.unavailable(GeminiCLIMessage.noPlan)
        }
        guard let project = projectID(from: payload["cloudaicompanionProject"]) else {
            throw ProviderError.unavailable(GeminiCLIMessage.noProject)
        }
        let planName = GeminiCLISession.nonBlankUntrimmed(payload["paidTier"]["name"].stringValue)
            ?? GeminiCLISession.nonBlankUntrimmed(currentTier["name"].stringValue)
        return (planName, project)
    }

    /// The Cloud project named by `cloudaicompanionProject`: a string, or an object whose `id` is one.
    static func projectID(from value: JSONValue) -> String? {
        GeminiCLISession.nonBlankUntrimmed(value.stringValue ?? value["id"].stringValue)
    }

    /// The quota windows of a `retrieveUserQuota` payload, in order of first appearance.
    /// Buckets with the same rounded remaining fraction and the same reset time share one window.
    static func windows(fromQuota payload: JSONValue, now: Date) -> [QuotaWindow] {
        var groups: [BucketGroup] = []
        var groupIndex: [BucketKey: Int] = [:]
        for bucket in payload["buckets"].arrayValue ?? [] {
            guard let model = GeminiCLISession.nonBlankUntrimmed(bucket["modelId"].stringValue) else { continue }
            let resetsAt = FlexibleDateParser.date(from: bucket["resetTime"])
            let reported = bucket["remainingFraction"].doubleValue
            // The service omits zero values: a bucket that has a reset time but no fraction is fully used.
            guard reported != nil || resetsAt != nil else { continue }
            let remaining = QuotaWindow.clamp(reported ?? 0)
            let key = BucketKey(remainingTenThousandths: Int((remaining * 10_000).rounded()), resetsAt: resetsAt)
            if let index = groupIndex[key] {
                groups[index].add(model)
            } else {
                groupIndex[key] = groups.count
                groups.append(BucketGroup(key: key, usedFraction: 1 - remaining, model: model))
            }
        }
        var taken = Set<String>()
        return groups.map { window(for: $0, now: now, taken: &taken) }
    }

    /// The title of a window: one model name, two names joined with a comma, or the first name and a count of the rest.
    static func title(for models: [String]) -> String {
        let names = models.map(prettyName)
        if names.count > 2, let first = names.first {
            return "\(first) + \(names.count - 1) more"
        }
        return names.joined(separator: ", ")
    }

    /// `gemini-2.5-pro` becomes `Gemini 2.5 Pro`: words are split on hyphens, alphabetic words are capitalized and numbers are kept.
    static func prettyName(_ modelID: String) -> String {
        let words = modelID.split(separator: "-").map { word -> String in
            guard word.allSatisfy(\.isLetter) else { return String(word) }
            return String(word.prefix(1)).uppercased() + String(word.dropFirst())
        }
        let name = words.joined(separator: " ")
        return name.isEmpty ? modelID : name
    }

    private static func window(for group: BucketGroup, now: Date, taken: inout Set<String>) -> QuotaWindow {
        let resetsAt = group.key.resetsAt
        let isDaily = resetsAt.map { $0.timeIntervalSince(now) <= dailyHorizon } ?? false
        return QuotaWindow(
            id: uniqueID("model:" + group.leadingModel, taken: &taken),
            kind: isDaily ? .daily : .custom,
            title: title(for: group.models),
            usedFraction: group.usedFraction,
            resetsAt: resetsAt,
            duration: isDaily ? dailyDuration : nil
        )
    }

    /// `base` when no earlier window took it, otherwise `base#2`, `base#3`, … so that window ids stay unique.
    private static func uniqueID(_ base: String, taken: inout Set<String>) -> String {
        var candidate = base
        var suffix = 2
        while taken.contains(candidate) {
            candidate = "\(base)#\(suffix)"
            suffix += 1
        }
        taken.insert(candidate)
        return candidate
    }

    /// The limit a bucket belongs to: its remaining fraction in ten-thousandths, and its reset time.
    private struct BucketKey: Hashable {
        let remainingTenThousandths: Int
        let resetsAt: Date?
    }

    /// Buckets that share one limit. Holds model names and the first bucket’s usage only.
    private struct BucketGroup {
        let key: BucketKey
        let usedFraction: Double
        /// Distinct model names in order of first appearance; titles are built from these.
        private(set) var models: [String]
        /// The alphabetically first model name; the window id is built from it.
        private(set) var leadingModel: String

        init(key: BucketKey, usedFraction: Double, model: String) {
            self.key = key
            self.usedFraction = usedFraction
            models = [model]
            leadingModel = model
        }

        mutating func add(_ model: String) {
            guard !models.contains(model) else { return }
            models.append(model)
            if model < leadingModel {
                leadingModel = model
            }
        }
    }
}
