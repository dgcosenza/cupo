import SwiftUI
import CupoCore

/// One window of an agent as a card: its ring and numbers, when it resets, how far through the window the agent is, its
/// forecast and its usage history. The ring, the numbers and the reset lines are read at the moment a reset passes, so a
/// window that has reset shows as empty at once; the chart and the forecast follow the detail’s own clock.
struct WindowDetailPanel: View {
    let window: QuotaWindow
    let history: [HistoryPoint]
    let now: Date
    /// When the window’s usage was observed: the last successful reading, or the cache’s own timestamp.
    let readingAt: Date
    let mode: UsageDisplayMode
    let locale: Locale
    let tintRGB: HexRGB
    /// When set, the ring and the time bar draw in from zero after this delay the first time the panel appears.
    var entranceDelay: TimeInterval? = nil
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        let elapsed = Forecast.make(window: window, history: history, now: now, readingDate: readingAt).elapsedFraction
        let showsChart = AgentDetailPresentation.showsHistoryChart(for: window)
        let tokenRows = TokenBreakdownRows.rows(for: window, now: now)
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            LiveWindowPresentation(window: window, mode: mode, locale: locale, now: now) { presentation in
                HStack(alignment: .top, spacing: Theme.Spacing.m) {
                    gauge(presentation)
                    details(presentation)
                }
            }
            if let elapsed {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    WindowElapsedBar(fraction: elapsed)
                    Text(verbatim: AgentDetailPresentation.elapsedCaption(elapsed))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            // The panel’s title is right above the forecast, so the sentence is written bare.
            if AgentDetailPresentation.showsForecast(for: window) {
                ForecastFooter(window: window, history: history, now: now, readingDate: readingAt, namesWindow: false)
            }
            if let tokenRows {
                TokenBreakdownBlock(rows: tokenRows)
            }
            if showsChart {
                HistoryChartView(window: window, history: history, now: now, readingAt: readingAt,
                                 tintRGB: tintRGB, locale: locale)
            }
        }
        // A panel keeps its own height and starts at the top, so a window that has not started is not drawn as a tall,
        // mostly empty card beside a charted neighbour.
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .cupoCard()
    }

    /// The ring with the numeral and caption inside it. A disabled window is faded, and its label is read as one element.
    private func gauge(_ presentation: WindowPresentation) -> some View {
        ZStack {
            UsageRing(
                usedFraction: presentation.gaugeFraction,
                lineWidth: AgentDetailLayout.ringLineWidth,
                isDisabled: presentation.isDisabled,
                isUnknown: !presentation.hasReading,
                entranceDelay: entranceDelay,
                gaugeColor: presentation.gaugeColor,
                trackColor: presentation.gaugeTrackColor
            )
            VStack(spacing: 0) {
                Text(verbatim: presentation.value)
                    .font(Theme.numeral(size: AgentDetailLayout.numeralSize))
                    .monospacedDigit()
                    .foregroundStyle(presentation.headlineColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    // The numeral rolls to its new value, as on the cards, and only when movement is allowed.
                    .contentTransition(motion.allowsMovement ? .numericText(value: presentation.usedFraction) : .identity)
                // A disabled window’s dash has no caption, so no empty line is laid out beneath it and the dash stays centred.
                if !presentation.caption.isEmpty {
                    Text(LocalizedStringKey(presentation.caption))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(AgentDetailLayout.ringLabelInset)
            .opacity(presentation.isDisabled ? Theme.disabledWindowOpacity : 1)
            // The value moves the numeral, so Reduce Motion leaves it to change at once, as the ring does.
            .animation(motion.movement(Motion.gauge), value: presentation.usedFraction)
            .animation(motion.animation(Motion.state), value: presentation.headlineColor)
        }
        .frame(width: AgentDetailLayout.ringSize, height: AgentDetailLayout.ringSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
    }

    /// The title, the two shares, and the reset line with its clock time, then the token figures beneath them.
    private func details(_ presentation: WindowPresentation) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(presentation.titleKey)
                .font(.title3.weight(.semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            // A window without a current reading has no share to split, so only its note stands in for the shares.
            if presentation.hasReading,
               let shares = AgentDetailPresentation.usedAndLeft(
                   usedFraction: presentation.usedFraction,
                   isDisabled: presentation.isDisabled
               ) {
                Text(verbatim: shares)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Text(LocalizedStringKey(presentation.statusLine))
                .font(.callout)
                .monospacedDigit()
                .contentTransition(presentation.countsDownByMinute && motion.allowsMovement ? .numericText(countsDown: true) : .identity)
            if let reset = presentation.resetLine {
                Text(LocalizedStringKey(reset))
                    .font(.callout)
                    .monospacedDigit()
                    .contentTransition(presentation.countsDownByMinute && motion.allowsMovement ? .numericText(countsDown: true) : .identity)
            }
            // The presentation decides whether the reset is still ahead, so the clock time goes the moment it passes. The
            // time itself is written by the detail’s formatter, the one place every clock time in the detail goes through.
            if presentation.absoluteTime != nil, let resetsAt = window.resetsAt {
                Text(verbatim: AgentDetailPresentation.resetTime(resetsAt, now: now, locale: locale))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let tokens = WindowTokenLine.text(for: presentation, showsTokens: true) {
                WindowTokenLineView(text: tokens)
                    .padding(.top, Theme.Spacing.xxs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A thin bar that shows how far through its span a window is. It is grey rather than coloured, because colour carries
/// severity and this bar measures time, not usage.
private struct WindowElapsedBar: View {
    let fraction: Double
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                Capsule()
                    .fill(.secondary)
                    .frame(width: BarGeometry.fillWidth(total: proxy.size.width, usedFraction: fraction))
            }
        }
        .frame(height: AgentDetailLayout.elapsedBarHeight)
        .animation(motion.movement(Motion.gauge), value: fraction)
        .accessibilityHidden(true)
    }
}
