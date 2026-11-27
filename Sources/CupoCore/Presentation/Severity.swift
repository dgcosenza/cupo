import Foundation

/// How alarming a window’s usage is, ordered from calm to exhausted.
public enum Severity: Int, Comparable, CaseIterable, Sendable {
    case normal
    case elevated
    case warning
    case critical
    case exhausted

    /// The severity of a used fraction: under 60% normal, under 80% elevated, under 90% warning,
    /// under 99.5% critical, otherwise exhausted. Values outside `0...1` are clamped first.
    public init(usedFraction: Double) {
        let value = FractionMath.clampedUnit(usedFraction)
        switch value {
        case ..<0.60: self = .normal
        case ..<0.80: self = .elevated
        case ..<0.90: self = .warning
        case ..<0.995: self = .critical
        default: self = .exhausted
        }
    }

    /// The severity of a window’s usage, or `nil` for a window that does not count (see `WindowRanking.reportsUsage`):
    /// a window without a current reading has no usage to colour, just as a disabled window has none.
    public init?(window: QuotaWindow) {
        guard WindowRanking.reportsUsage(window) else { return nil }
        self.init(usedFraction: window.usedFraction)
    }

    /// Orders severities from `normal` up to `exhausted`.
    public static func < (lhs: Severity, rhs: Severity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
