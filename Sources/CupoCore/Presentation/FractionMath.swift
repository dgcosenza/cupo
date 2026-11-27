import Foundation

/// Numeric guards shared by the presentation code, so untrusted values never reach a format or a division.
enum FractionMath {
    /// Clamps a value into `0...1`. NaN counts as zero, matching `QuotaWindow.clamp`.
    static func clampedUnit(_ value: Double) -> Double {
        if value.isNaN { return 0 }
        return min(1, max(0, value))
    }
}
