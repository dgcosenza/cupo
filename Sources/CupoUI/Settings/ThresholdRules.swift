import Foundation
import CupoCore

/// The editing rules of the warning levels: one to three values between 50 and 99, kept sorted and unique. Every rule
/// takes the current list and returns the new one, so the view writes the result back in one step.
enum ThresholdRules {
    /// The levels a user may choose.
    static let range = 50...99
    /// The most levels a user may keep.
    static let maximumCount = 3
    /// The level a new level is placed nearest to.
    static let preferredNewLevel = 90

    /// The levels as the user sees them: values outside the range or repeated are dropped, the rest sorted, and at most
    /// `maximumCount` are kept. An empty result gives the default levels, so there is always one to show.
    static func displayed(_ stored: [Int]) -> [Int] {
        let levels = Array(Set(stored.filter { range.contains($0) })).sorted()
        guard !levels.isEmpty else { return AppSettings.defaultWarningThresholds }
        return Array(levels.prefix(maximumCount))
    }

    /// `true` when another level may be added.
    static func canAdd(count: Int) -> Bool {
        count < maximumCount
    }

    /// `true` when a level may be removed: at least one always stays.
    static func canRemove(count: Int) -> Bool {
        count > 1
    }

    /// The list with one more level, the free value nearest to `preferredNewLevel` (the lower one on a tie). A full list
    /// is returned unchanged.
    static func adding(to list: [Int]) -> [Int] {
        let levels = displayed(list)
        guard canAdd(count: levels.count) else { return levels }
        let free = range.filter { !levels.contains($0) }
        guard let level = free.min(by: isNearerPreferred) else { return levels }
        return (levels + [level]).sorted()
    }

    /// The list without the level at `index`. The last level cannot be removed, and an index outside the list changes nothing.
    static func removing(at index: Int, from list: [Int]) -> [Int] {
        let levels = displayed(list)
        guard canRemove(count: levels.count), levels.indices.contains(index) else { return levels }
        var result = levels
        result.remove(at: index)
        return result
    }

    /// The list with the level at `index` moved to `level`. Moving onto a level that is already taken continues in the same
    /// direction to the next free one. When no free level is left in the range, the list is returned unchanged.
    static func changing(_ list: [Int], at index: Int, to level: Int) -> [Int] {
        let levels = displayed(list)
        guard levels.indices.contains(index) else { return levels }
        let taken = Set(levels.indices.filter { $0 != index }.map { levels[$0] })
        let direction = level >= levels[index] ? 1 : -1
        var candidate = clamped(level)
        while taken.contains(candidate) {
            candidate += direction
        }
        guard range.contains(candidate) else { return levels }
        var result = levels
        result[index] = candidate
        return result.sorted()
    }

    /// `value` limited to the range.
    static func clamped(_ value: Int) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// The order used to choose a new level: nearer to the preferred level first, then the lower value.
    private static func isNearerPreferred(_ lhs: Int, _ rhs: Int) -> Bool {
        let lhsDistance = abs(lhs - preferredNewLevel)
        let rhsDistance = abs(rhs - preferredNewLevel)
        if lhsDistance != rhsDistance {
            return lhsDistance < rhsDistance
        }
        return lhs < rhs
    }
}
