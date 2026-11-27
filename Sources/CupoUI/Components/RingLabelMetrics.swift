import CoreGraphics

/// The stroke and the label sizes of a ring, derived from the ring’s side so that every ring scales the same way.
struct RingLabelMetrics: Equatable {
    /// The side of the ring the other values were derived from.
    let ringSize: CGFloat
    /// The stroke width: 10.5% of the side, kept between 3 and 12 points (about 12 at 112 pt).
    let lineWidth: CGFloat
    /// The numeral’s font size: 25% of the side, never below 9 points.
    let valueSize: CGFloat
    /// The caption’s font size: 13% of the side, kept between 9.5 and 13 points.
    let captionSize: CGFloat
    /// The horizontal inset of the label: the stroke plus 9% of the side. An inset equal to the stroke lets a
    /// four-character numeral such as "100%" touch the track at its top corners; with this inset the numeral shrinks a
    /// little instead.
    let labelInset: CGFloat

    init(ringSize: CGFloat) {
        self.ringSize = ringSize
        lineWidth = min(12, max(3, ringSize * 0.105))
        valueSize = max(9, ringSize * 0.25)
        captionSize = min(13, max(9.5, ringSize * 0.13))
        labelInset = lineWidth + ringSize * 0.09
    }

    /// The width the label may use: the ring less the inset on each side.
    var labelWidth: CGFloat {
        ringSize - 2 * labelInset
    }
}
