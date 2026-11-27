import Foundation
import CupoCore

/// Maps the content of one Grok Bot weekly-usage cache entry to a `ProviderReading`. It reads no file.
enum GrokBotUsageMapper {
    /// The length of the standard weekly window, in seconds.
    static let weeklyDuration: TimeInterval = StandardWindow.weekly.duration

    /// - Parameter data: The bytes of the cache entry, as stored on disk.
    static func reading(from data: Data) throws -> ProviderReading {
        let document: JSONValue
        do {
            document = try JSONValue.parse(data)
        } catch {
            throw ProviderError.invalidResponse(GrokBotMessages.unreadable)
        }
        // Only a present reading is shown; any other state means the app has not recorded one yet.
        let value = document["value"]
        guard value["kind"].stringValue == "present" else {
            throw ProviderError.unavailable(GrokBotMessages.noReading)
        }
        let record = value["reading"]
        let usage = record["usage"]
        guard let percentUsed = usage["percentUsed"].doubleValue else {
            throw ProviderError.invalidResponse(GrokBotMessages.unreadable)
        }
        // A reset time in the past is kept as the file states it: the UI projects it, not the provider.
        let window = QuotaWindow(
            id: StandardWindow.weekly.id,
            kind: StandardWindow.weekly.kind,
            title: StandardWindow.weekly.title,
            usedFraction: percentUsed / 100,
            resetsAt: instant(usage["nextResetMs"]),
            duration: weeklyDuration
        )
        return ProviderReading(
            windows: [window],
            planName: usage["grokPlanLabel"].nonBlankText,
            source: .localCache,
            dataAsOf: instant(record["readAtMs"])
        )
    }

    /// The last second that a four-digit year can state, 9999-12-31T23:59:59Z, in Unix seconds.
    private static let latestPlausibleSeconds: TimeInterval = 253_402_300_799

    /// An instant sent as Unix milliseconds or as ISO 8601 text. A number written as text counts as that number.
    /// `nil` when the value is unreadable or outside the calendar: after the Unix epoch and no later than year 9999.
    /// Such a time cannot be a reset or a read, and showing it would print a nonsense countdown or age.
    /// The epoch itself is treated as unset, not as a time.
    private static func instant(_ value: JSONValue) -> Date? {
        let date: Date?
        if let parsed = FlexibleDateParser.date(from: value) {
            date = parsed
        } else if case .string = value, let number = value.doubleValue {
            date = FlexibleDateParser.date(from: .number(number))
        } else {
            date = nil
        }
        guard let date else {
            return nil
        }
        let seconds = date.timeIntervalSince1970
        return seconds > 0 && seconds <= latestPlausibleSeconds ? date : nil
    }
}
