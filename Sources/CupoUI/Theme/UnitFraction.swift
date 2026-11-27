/// Clamps fractions before they reach a drawing or a number format. NaN counts as zero, as it does in the Core.
enum UnitFraction {
    /// The value within `0...1`.
    static func clamped(_ value: Double) -> Double {
        if value.isNaN { return 0 }
        return min(1, max(0, value))
    }
}
