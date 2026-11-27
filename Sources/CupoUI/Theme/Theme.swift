import SwiftUI

/// The design tokens of DESIGN.md section 2: spacing, radii, card metrics, disabled opacity, motion and numerals.
public enum Theme {
    /// The spacing scale: 4, 8, 12, 16, 20 and 24 points.
    public enum Spacing {
        public static let xxs: CGFloat = 4
        public static let xs: CGFloat = 8
        public static let s: CGFloat = 12
        public static let m: CGFloat = 16
        public static let l: CGFloat = 20
        public static let xl: CGFloat = 24
    }

    /// Corner radius of a card, drawn with continuous corners.
    public static let cardCornerRadius: CGFloat = 16
    /// Corner radius of a surface nested inside a card, such as a banner: the card radius less its padding.
    public static let insetCornerRadius: CGFloat = 12
    /// Padding inside a card.
    public static let cardPadding: CGFloat = 16
    /// Space between cards in a grid.
    public static let gridGutter: CGFloat = 16
    /// Width of the hairline stroke around a card.
    public static let cardStrokeWidth: CGFloat = 0.5
    /// Opacity of the black card shadow.
    public static let cardShadowOpacity: Double = 0.08
    /// Shadow radius of a card at rest, and while the pointer is over it.
    public static let cardShadowRadius: CGFloat = 6
    public static let cardHoverShadowRadius: CGFloat = 10
    /// Downward offset of the card shadow.
    public static let cardShadowOffsetY: CGFloat = 2

    /// Opacity of a disabled window’s gauge.
    public static let disabledWindowOpacity: Double = 0.4
    /// Opacity of a card whose agent is disabled.
    public static let disabledCardOpacity: Double = 0.55
    /// Opacity of an icon-only control that is disabled, close to the system’s own disabled look.
    public static let disabledControlOpacity: Double = 0.4

    /// The rounded, semibold numeral used inside gauges. Callers add `.monospacedDigit()`.
    public static func numeral(size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }
}
