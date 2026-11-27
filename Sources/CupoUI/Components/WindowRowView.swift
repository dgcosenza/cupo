import SwiftUI
import CupoCore

/// One window on a line: its title with the absolute reset time beneath it, a usage bar, the headline and the reset
/// line. The columns have fixed widths sized for a 340-point popover, so the bar keeps room to read and long text
/// wraps rather than being cut off. The row is a single accessibility element.
public struct WindowRowView: View {
    private let window: QuotaWindow
    /// `false` leaves the token figures out, as the menu bar popover does.
    private let showsTokenSummary: Bool
    private let entranceDelay: TimeInterval?
    @Environment(AppModel.self) private var model
    @Environment(\.cupoMotion) private var motion

    /// - Parameters:
    ///   - window: the window to show; a reset time that has passed shows the window without a current reading.
    ///   - showsTokenSummary: whether the token figures of the window are drawn beneath the row.
    ///   - entranceDelay: when set, the bar draws in from zero after this delay the first time the row appears.
    public init(window: QuotaWindow, showsTokenSummary: Bool = true, entranceDelay: TimeInterval? = nil) {
        self.window = window
        self.showsTokenSummary = showsTokenSummary
        self.entranceDelay = entranceDelay
    }

    public var body: some View {
        LiveWindowPresentation(window: window, mode: model.settings.displayMode,
                               locale: model.settings.displayLocale, now: model.now) { presentation in
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                // The text is faded element by element. The bar fades itself, so fading the whole row as well would multiply the
                // two and leave a disabled bar at about 16% instead of the 40% that DESIGN specifies.
                HStack(alignment: .center, spacing: Theme.Spacing.xs) {
                    titles(presentation)
                        .frame(width: 88, alignment: .leading)
                        .opacity(WindowRowView.textOpacity(presentation))
                    RowBar(usedFraction: presentation.gaugeFraction, isDisabled: presentation.isDisabled,
                           hasReading: presentation.hasReading, entranceDelay: entranceDelay,
                           gaugeColor: presentation.gaugeColor, trackColor: presentation.gaugeTrackColor)
                        .equatable()
                        .frame(minWidth: 40, maxWidth: .infinity)
                    RowHeadline(value: presentation.value, caption: presentation.caption,
                                usedFraction: presentation.usedFraction, valueColor: presentation.headlineColor)
                        .equatable()
                        .opacity(WindowRowView.textOpacity(presentation))
                    // Wide enough for "Resets in 23h 59m" on one line, so that the rows of a list keep the same height.
                    statusColumn(presentation)
                        .frame(width: 96, alignment: .trailing)
                        .opacity(WindowRowView.textOpacity(presentation))
                }
                // The figures take the full width of the row, so they wrap instead of squeezing the columns above.
                if let tokens = WindowTokenLine.text(for: presentation, showsTokens: showsTokenSummary) {
                    WindowTokenLineView(text: tokens)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WindowTokenLine.spokenLabel(for: presentation, showsTokens: showsTokenSummary))
        }
    }

    private func titles(_ presentation: WindowPresentation) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(presentation.titleKey)
                .font(.callout)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let absolute = presentation.absoluteTime {
                // Secondary rather than DESIGN’s tertiary, which is too faint to read on a light card.
                Text(LocalizedStringKey(absolute))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// The status beside the bar: the note or countdown, and under it the reset countdown when a window without a
    /// current reading has both.
    private func statusColumn(_ presentation: WindowPresentation) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(LocalizedStringKey(presentation.statusLine))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .contentTransition(presentation.countsDownByMinute && motion.allowsMovement ? .numericText(countsDown: true) : .identity)
            if let reset = presentation.resetLine {
                Text(LocalizedStringKey(reset))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .monospacedDigit()
                    .contentTransition(presentation.countsDownByMinute && motion.allowsMovement ? .numericText(countsDown: true) : .identity)
            }
        }
    }
}

extension WindowRowView {
    /// The opacity of the row’s text: a disabled window’s text is faded to the same level as its gauge.
    static func textOpacity(_ presentation: WindowPresentation) -> Double {
        presentation.isDisabled ? Theme.disabledWindowOpacity : 1
    }
}

/// The usage bar of a row. Equal inputs skip the body, so a countdown tick does not redraw it.
@MainActor private struct RowBar: View, Equatable {
    let usedFraction: Double
    let isDisabled: Bool
    let hasReading: Bool
    let entranceDelay: TimeInterval?
    /// The colour of the fill: green while left remains, red at 0% left.
    let gaugeColor: Color
    /// The colour of an empty bar at 0% left, or `nil` for the neutral track.
    let trackColor: Color?

    var body: some View {
        UsageBar(usedFraction: usedFraction, height: 6, isDisabled: isDisabled, isUnknown: !hasReading,
                 entranceDelay: entranceDelay, gaugeColor: gaugeColor, trackColor: trackColor)
    }

    nonisolated static func == (lhs: RowBar, rhs: RowBar) -> Bool {
        lhs.usedFraction == rhs.usedFraction && lhs.isDisabled == rhs.isDisabled && lhs.hasReading == rhs.hasReading
            && lhs.entranceDelay == rhs.entranceDelay && lhs.gaugeColor == rhs.gaugeColor
            && lhs.trackColor == rhs.trackColor
    }
}

/// The headline numeral and its caption ("78%" "left"). Equal inputs skip the body, so a countdown tick does not
/// redraw it, and the numeral rolls only when its value changes and movement is allowed.
@MainActor private struct RowHeadline: View, Equatable {
    let value: String
    let caption: String
    let usedFraction: Double
    /// The colour of the numeral: green while the remaining display mode shows a positive share left.
    let valueColor: Color
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        let transition: ContentTransition = motion.allowsMovement ? .numericText(value: usedFraction) : .identity
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxs) {
            Text(verbatim: value)
                .font(Theme.numeral(size: 13))
                .monospacedDigit()
                .foregroundStyle(valueColor)
            // A window’s dash has no caption, so the spacing before a caption is not added after the dash.
            if !caption.isEmpty {
                Text(LocalizedStringKey(caption))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .contentTransition(transition)
        // The numeral moves when its value changes, so Reduce Motion leaves it to change at once.
        .animation(motion.movement(Motion.gauge), value: usedFraction)
        .animation(motion.animation(Motion.state), value: valueColor)
    }

    nonisolated static func == (lhs: RowHeadline, rhs: RowHeadline) -> Bool {
        lhs.value == rhs.value && lhs.caption == rhs.caption && lhs.usedFraction == rhs.usedFraction
            && lhs.valueColor == rhs.valueColor
    }
}
