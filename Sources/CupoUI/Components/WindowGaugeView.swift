import SwiftUI
import CupoCore

/// One window as a ring with its numeral inside, beside the title, the reset lines and the absolute reset time.
/// The whole gauge is a single accessibility element.
public struct WindowGaugeView: View {
    private let window: QuotaWindow
    private let ringSize: CGFloat
    private let entranceDelay: TimeInterval?
    @Environment(AppModel.self) private var model
    @Environment(\.cupoMotion) private var motion

    /// - Parameters:
    ///   - window: the window to show; a reset time that has passed shows the window without a current reading.
    ///   - ringSize: the side of the ring in points.
    ///   - entranceDelay: when set, the ring draws in from zero after this delay the first time the gauge appears.
    public init(window: QuotaWindow, ringSize: CGFloat = 56, entranceDelay: TimeInterval? = nil) {
        self.window = window
        self.ringSize = ringSize
        self.entranceDelay = entranceDelay
    }

    public var body: some View {
        LiveWindowPresentation(window: window, mode: model.settings.displayMode,
                               locale: model.settings.displayLocale, now: model.now) { presentation in
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(alignment: .top, spacing: Theme.Spacing.s) {
                    GaugeFace(
                        value: presentation.value,
                        caption: presentation.caption,
                        usedFraction: presentation.gaugeFraction,
                        valueColor: presentation.headlineColor,
                        gaugeColor: presentation.gaugeColor,
                        trackColor: presentation.gaugeTrackColor,
                        isDisabled: presentation.isDisabled,
                        hasReading: presentation.hasReading,
                        ringSize: ringSize,
                        entranceDelay: entranceDelay
                    )
                    .equatable()
                    details(presentation)
                }
                // The token figures sit beneath the reset lines, across the gauge, as a caption.
                if let tokens = WindowTokenLine.text(for: presentation, showsTokens: true) {
                    WindowTokenLineView(text: tokens)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WindowTokenLine.spokenLabel(for: presentation, showsTokens: true))
        }
    }

    private func details(_ presentation: WindowPresentation) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(presentation.titleKey)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(LocalizedStringKey(presentation.statusLine))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(presentation.countsDownByMinute && motion.allowsMovement ? .numericText(countsDown: true) : .identity)
            if let reset = presentation.resetLine {
                Text(LocalizedStringKey(reset))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(presentation.countsDownByMinute && motion.allowsMovement ? .numericText(countsDown: true) : .identity)
            }
            if let absolute = presentation.absoluteTime {
                // Secondary rather than DESIGN’s tertiary: tertiary measures about 1.9:1 on a light card, too faint to read.
                Text(LocalizedStringKey(absolute))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The ring and the numeral inside it. A countdown tick rebuilds the surrounding gauge every second, so this part is
/// `Equatable` and is skipped unless its own inputs changed: the ring only moves when usage or the reset changes.
@MainActor private struct GaugeFace: View, Equatable {
    let value: String
    let caption: String
    let usedFraction: Double
    /// The colour of the numeral: green while the remaining display mode shows a positive share left.
    let valueColor: Color
    /// The colour of the ring arc: green while left remains, red at 0% left.
    let gaugeColor: Color
    /// The colour of an empty ring at 0% left, or `nil` for the neutral track.
    let trackColor: Color?
    let isDisabled: Bool
    let hasReading: Bool
    let ringSize: CGFloat
    let entranceDelay: TimeInterval?
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        let metrics = RingLabelMetrics(ringSize: ringSize)
        // The numeral rolls to its new value only when movement is allowed; otherwise it changes at once.
        let transition: ContentTransition = motion.allowsMovement ? .numericText(value: usedFraction) : .identity
        ZStack {
            UsageRing(
                usedFraction: usedFraction,
                lineWidth: metrics.lineWidth,
                isDisabled: isDisabled,
                isUnknown: !hasReading,
                entranceDelay: entranceDelay,
                gaugeColor: gaugeColor,
                trackColor: trackColor
            )
            VStack(spacing: 0) {
                Text(verbatim: value)
                    .font(Theme.numeral(size: metrics.valueSize))
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(transition)
                // A window’s dash has no caption, so no empty line is laid out beneath it.
                if !caption.isEmpty {
                    Text(LocalizedStringKey(caption))
                        .font(.system(size: metrics.captionSize, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .frame(width: metrics.labelWidth)
            .opacity(isDisabled ? Theme.disabledWindowOpacity : 1)
            // The numeral rolls only inside an animation, so the value change carries the same motion as the ring. It moves,
            // so Reduce Motion leaves it to change at once: only opacity may fade under that setting.
            .animation(motion.movement(Motion.gauge), value: usedFraction)
            .animation(motion.animation(Motion.state), value: valueColor)
        }
        .frame(width: ringSize, height: ringSize)
    }

    nonisolated static func == (lhs: GaugeFace, rhs: GaugeFace) -> Bool {
        lhs.value == rhs.value && lhs.caption == rhs.caption && lhs.usedFraction == rhs.usedFraction
            && lhs.valueColor == rhs.valueColor && lhs.gaugeColor == rhs.gaugeColor
            && lhs.trackColor == rhs.trackColor
            && lhs.isDisabled == rhs.isDisabled && lhs.hasReading == rhs.hasReading && lhs.ringSize == rhs.ringSize
            && lhs.entranceDelay == rhs.entranceDelay
    }
}
