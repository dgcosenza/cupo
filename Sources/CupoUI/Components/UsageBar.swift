import CoreGraphics
import SwiftUI
import CupoCore

/// A full-width capsule that shows the used part of a window, coloured by severity over a quaternary track. A window
/// without a current reading shows its track alone, with no fill and no colour.
public struct UsageBar: View {
    private let usedFraction: Double
    private let height: CGFloat
    private let isDisabled: Bool
    private let isUnknown: Bool
    private let entranceDelay: TimeInterval?
    /// When set, colours the fill with this colour instead of the severity colour.
    private let gaugeColor: Color?
    /// When set, colours the track with this colour instead of the neutral one.
    private let trackColor: Color?
    /// `true` once the bar has drawn in from zero, so that it does so only the first time it appears.
    @State private var hasEntered = false
    @Environment(\.cupoMotion) private var motion

    /// - Parameters:
    ///   - usedFraction: the used part of the window; values outside `0...1` are clamped.
    ///   - height: the bar’s height in points.
    ///   - isDisabled: `true` draws the bar faded, with a secondary-colour fill.
    ///   - isUnknown: `true` for a window without a current reading: the track is drawn with no fill and no colour.
    ///   - entranceDelay: when set, the fill draws in from zero after this delay the first time the bar appears.
    ///   - gaugeColor: when set, colours the fill with this colour instead of the severity colour.
    ///   - trackColor: when set, colours the track with this colour instead of the neutral one.
    public init(
        usedFraction: Double,
        height: CGFloat = 6,
        isDisabled: Bool = false,
        isUnknown: Bool = false,
        entranceDelay: TimeInterval? = nil,
        gaugeColor: Color? = nil,
        trackColor: Color? = nil
    ) {
        self.usedFraction = UnitFraction.clamped(usedFraction)
        self.height = height
        self.isDisabled = isDisabled
        self.isUnknown = isUnknown
        self.entranceDelay = entranceDelay
        self.gaugeColor = gaugeColor
        self.trackColor = trackColor
    }

    public var body: some View {
        let arc = GaugeFill.arcFraction(usedFraction: usedFraction, hasReading: !isUnknown)
        let drawnFraction = drawsEntrance && !hasEntered ? 0 : arc
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor ?? Color(nsColor: .quaternaryLabelColor))
                Capsule()
                    .fill(fillColor)
                    .frame(width: BarGeometry.fillWidth(total: proxy.size.width, usedFraction: drawnFraction))
            }
        }
        .frame(height: height)
        .opacity(isDisabled ? Theme.disabledWindowOpacity : 1)
        .animation(motion.movement(Motion.gauge), value: arc)
        .animation(motion.animation(Motion.state), value: severity)
        .animation(motion.animation(Motion.state), value: gaugeColor)
        .onAppear {
            guard drawsEntrance, !hasEntered, let entranceDelay else { return }
            withAnimation(motion.movement(Motion.gauge)?.delay(entranceDelay)) {
                hasEntered = true
            }
        }
        .accessibilityHidden(true)
    }

    /// Whether the fill draws in from zero: an entrance is asked for and motion is allowed.
    private var drawsEntrance: Bool {
        entranceDelay != nil && motion.allowsMovement
    }

    /// The severity that colours the fill, or `nil` for a neutral bar.
    private var severity: Severity? {
        GaugeFill.severity(usedFraction: usedFraction, hasReading: !isUnknown, isDisabled: isDisabled)
    }

    private var fillColor: Color {
        if let gaugeColor { return gaugeColor }
        if isDisabled { return .secondary }
        guard let severity else { return .secondary }
        return SeverityStyle.color(for: severity)
    }
}

/// The width of a bar’s fill, kept pure so that its edge cases can be tested.
enum BarGeometry {
    /// The filled share of `total`, never negative, never wider than `total`.
    static func fillWidth(total: CGFloat, usedFraction: Double) -> CGFloat {
        guard total.isFinite, total > 0 else { return 0 }
        return total * CGFloat(UnitFraction.clamped(usedFraction))
    }
}
