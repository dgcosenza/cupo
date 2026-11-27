import Foundation
import CupoCore

/// Maps a parsed billing document to a reading. Pure: no I/O, so it is tested without the fetch flow.
enum GrokBuildUsageMapper {
    /// The reading for one billing document. The root must be an object; the rest is read tolerantly, except the credit figure.
    static func reading(from root: JSONValue, planName: String?, accountLabel: String?) throws -> ProviderReading {
        guard root.objectValue != nil else {
            throw ProviderError.invalidResponse(GrokBuildMessage.unreadable)
        }
        let config = root["config"]
        let usageWindow = try window(from: config)
        return ProviderReading(
            windows: [usageWindow],
            planName: planName,
            accountLabel: accountLabel,
            facts: GrokBuildProductUsage.facts(from: config),
            source: .liveAPI
        )
    }

    /// The one window: the billing period’s credit usage, resetting at the period’s end.
    static func window(from config: JSONValue) throws -> QuotaWindow {
        let percent = try creditPercent(in: config)
        let period = config["currentPeriod"]
        // Each date falls back to its flat billing-period field when the current period lacks it.
        let start = FlexibleDateParser.date(from: period["start"]) ?? FlexibleDateParser.date(from: config["billingPeriodStart"])
        let end = FlexibleDateParser.date(from: period["end"]) ?? FlexibleDateParser.date(from: config["billingPeriodEnd"])
        let measured = GrokBuildPeriod.measuredLength(start: start, end: end)
        let descriptor = GrokBuildPeriod.descriptor(type: period["type"].stringValue, measured: measured)
        return QuotaWindow(
            id: descriptor.id,
            kind: descriptor.kind,
            title: descriptor.title,
            usedFraction: percent / 100,
            resetsAt: end,
            duration: GrokBuildPeriod.duration(of: descriptor, measured: measured)
        )
    }

    /// The credit usage in percent. Absent or `null` means the service reported no usage; any other non-number is an unreadable answer.
    static func creditPercent(in config: JSONValue) throws -> Double {
        let value = config["creditUsagePercent"]
        if value.isNull {
            throw ProviderError.unavailable(GrokBuildMessage.noCreditUsage)
        }
        guard let percent = value.doubleValue else {
            throw ProviderError.invalidResponse(GrokBuildMessage.unreadable)
        }
        return percent
    }
}
