import CoreGraphics

/// The measurements of the agent detail, in points, as DESIGN.md section 5 sets them.
enum AgentDetailLayout {
    /// The widest the column of content may grow. Wider windows centre it.
    static let contentWidth: CGFloat = 880
    /// The padding around the column.
    static let padding: CGFloat = 24
    /// The side of the agent’s icon in the header.
    static let iconSize: CGFloat = 56
    /// The narrowest a window panel may be. Panels share a row only when the column is wide enough for two.
    static let panelMinimumWidth: CGFloat = 380
    /// The side of a window’s ring.
    static let ringSize: CGFloat = 112
    /// The width of a window’s ring stroke.
    static let ringLineWidth: CGFloat = 12
    /// The inset of the numeral from the ring’s edge. A four-character numeral such as "100%" scales down a little rather
    /// than touching the inner edge of the stroke.
    static let ringLabelInset: CGFloat = 18
    /// The size of the numeral inside a window’s ring.
    static let numeralSize: CGFloat = 34
    /// The height of the history chart, or of the caption that stands in for it.
    static let chartHeight: CGFloat = 150
    /// The height of the thin bar that shows how far through its window the agent is.
    static let elapsedBarHeight: CGFloat = 4
    /// The opacity of windows kept from an earlier success beneath a failed refresh, as on the agent card.
    static let staleOpacity: Double = 0.6
    /// The height of the placeholder shown while the windows are loading.
    static let loadingHeight: CGFloat = 96
    /// The height of the placeholder shown when the agent no longer exists.
    static let missingHeight: CGFloat = 360
}
