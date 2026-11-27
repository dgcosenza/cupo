import Foundation

/// Formats usage fractions as whole percentages that never show an end of the scale by accident of rounding.
public enum PercentFormatter {
    /// The whole percentage of a fraction. "0%" and "100%" appear only at the exact ends of the scale;
    /// "<1%" and ">99%" stand in where rounding would otherwise show "0%" or "100%".
    public static func percent(_ fraction: Double) -> String {
        let value = FractionMath.clampedUnit(fraction)
        if value <= 0 { return "0%" }
        if value >= 1 { return "100%" }
        let points = (value * 100).rounded()
        if points <= 0 { return "<1%" }
        if points >= 100 { return ">99%" }
        return "\(Int(points))%"
    }

    /// The headline of a window in the user’s display mode: ("78%", "left") when remaining, ("22%", "used") when used.
    /// A disabled window, or one without a current reading, has no meaningful number, so it reads as an em dash with no caption.
    public static func headline(for window: QuotaWindow, mode: UsageDisplayMode) -> (value: String, caption: String) {
        guard WindowRanking.reportsUsage(window) else { return ("—", "") }
        let used = FractionMath.clampedUnit(window.usedFraction)
        switch mode {
        case .remaining:
            // Usage too small to register against 1 leaves 1 - used equal to 1, which must still read as not full.
            let remaining = 1 - used
            let value = used > 0 && remaining >= 1 ? ">99%" : percent(remaining)
            return (value, String(localized: "left"))
        case .used:
            return (percent(used), String(localized: "used"))
        }
    }
}
