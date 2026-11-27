#if DEBUG
import Foundation

/// The identifier format that only the self-test reads: a card's identifier with the clock times of its windows appended.
enum SelfTestID {
    /// Separates a card's identifier from the clock times its windows show.
    static let clockSeparator = "|clock="
    /// Separates two clock times in a card's identifier.
    static let timeSeparator = ";"

    /// The identifier of an agent's card, followed by the clock times its windows show, such as "Today 17:49".
    static func card(_ id: UUID, clockTimes: [String]) -> String {
        AccessibilityID.overviewCard(id) + clockSeparator + clockTimes.joined(separator: timeSeparator)
    }

    /// The agent a card identifier names, or `nil` when the identifier does not name a card.
    static func cardAgent(in identifier: String?) -> UUID? {
        guard let identifier, identifier.hasPrefix(AccessibilityID.overviewCardPrefix) else { return nil }
        let uuidText = identifier.dropFirst(AccessibilityID.overviewCardPrefix.count).prefix(36)
        return UUID(uuidString: String(uuidText))
    }

    /// The clock times a card identifier carries, in the order of the card's windows.
    static func cardClockTimes(in identifier: String?) -> [String] {
        guard let identifier, let range = identifier.range(of: clockSeparator) else { return [] }
        return identifier[range.upperBound...]
            .components(separatedBy: timeSeparator)
            .filter { !$0.isEmpty }
    }
}
#endif
