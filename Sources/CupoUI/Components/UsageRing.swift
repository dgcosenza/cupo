import SwiftUI
import CupoCore

/// A ring that draws how much of a window is used. The arc starts at 12 o'clock, grows clockwise over a track and
/// takes its colour from the severity. A disabled window is drawn faded in the secondary colour, and a window without a
/// current reading shows its track alone: an unknown share has neither an arc nor a severity colour.
/// The ring fills the square it is given, with the stroke kept inside that square.
public struct UsageRing: View {
    private let usedFraction: Double
    private let lineWidth: CGFloat
    private let isDisabled: Bool
    private let isUnknown: Bool
    private let entranceDelay: TimeInterval?
    /// When set, colours the arc with this colour instead of the severity colour.
    private let gaugeColor: Color?
    /// When set, colours the track with this colour instead of the neutral one.
    private let trackColor: Color?
    /// `true` once the ring has drawn in from zero, so that it does so only the first time it appears.
    @State private var hasEntered = false
    @Environment(\.cupoMotion) private var motion

    /// - Parameters:
    ///   - usedFraction: the used part of the window; values outside `0...1` are clamped.
    ///   - lineWidth: the stroke width in points.
    ///   - isDisabled: `true` draws the ring faded, with a secondary-colour arc.
    ///   - isUnknown: `true` for a window without a current reading: the track is drawn with no arc and no colour.
    ///   - entranceDelay: when set, the arc draws in from zero after this delay the first time the ring appears, as a
    ///     card’s gauges do. `nil` draws the ring at its value at once.
    ///   - gaugeColor: when set, colours the arc with this colour instead of the severity colour.
    ///   - trackColor: when set, colours the track with this colour instead of the neutral one.
    public init(
        usedFraction: Double,
        lineWidth: CGFloat = 8,
        isDisabled: Bool = false,
        isUnknown: Bool = false,
        entranceDelay: TimeInterval? = nil,
        gaugeColor: Color? = nil,
        trackColor: Color? = nil
    ) {
        self.usedFraction = UnitFraction.clamped(usedFraction)
        self.lineWidth = lineWidth
        self.isDisabled = isDisabled
        self.isUnknown = isUnknown
        self.entranceDelay = entranceDelay
        self.gaugeColor = gaugeColor
        self.trackColor = trackColor
    }

    public var body: some View {
        let arc = GaugeFill.arcFraction(usedFraction: usedFraction, hasReading: !isUnknown)
        // The arc grows from zero only while the first entrance is pending and movement is allowed.
        let drawnArc = drawsEntrance && !hasEntered ? 0 : arc
        ZStack {
            Circle()
                .stroke(trackColor ?? Color(nsColor: .quaternaryLabelColor), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: drawnArc)
                .stroke(arcColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .aspectRatio(1, contentMode: .fit)
        .opacity(isDisabled ? Theme.disabledWindowOpacity : 1)
        // A value change moves the arc on the gauge spring; the colour cross-fades when the severity changes.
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

    /// Whether the arc draws in from zero: an entrance is asked for and motion is allowed.
    private var drawsEntrance: Bool {
        entranceDelay != nil && motion.allowsMovement
    }

    /// The severity that colours the arc, or `nil` for a neutral ring.
    private var severity: Severity? {
        GaugeFill.severity(usedFraction: usedFraction, hasReading: !isUnknown, isDisabled: isDisabled)
    }

    private var arcColor: Color {
        if let gaugeColor { return gaugeColor }
        if isDisabled { return .secondary }
        guard let severity else { return .secondary }
        return SeverityStyle.color(for: severity)
    }
}

/// What a gauge draws for a window, as pure rules so that they are tested without drawing.
enum GaugeFill {
    /// The used share a gauge draws: the clamped share for a window with a current reading, and nothing for one without,
    /// because an unknown share is not zero used.
    static func arcFraction(usedFraction: Double, hasReading: Bool) -> Double {
        hasReading ? UnitFraction.clamped(usedFraction) : 0
    }

    /// The severity that colours a gauge. A disabled window and a window without a current reading have none.
    static func severity(usedFraction: Double, hasReading: Bool, isDisabled: Bool) -> Severity? {
        guard hasReading, !isDisabled else { return nil }
        return Severity(usedFraction: usedFraction)
    }
}
