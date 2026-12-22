import Charts
import SwiftUI
import CupoCore

/// Contrast-aware tint selection for usage history charts so dark provider tints (such as Grok Build or xAI) stay
/// legible on dark cards and pale tints stay legible on light cards.
enum HistoryChartStyle {
    /// Minimum relative luminance for a chart line on a dark card.
    static let darkMinimumLuminance = 0.24
    /// Maximum relative luminance for a chart line on a light card.
    static let lightMaximumLuminance = 0.55

    /// Relative sRGB luminance in `0...1` (WCAG 2.x definition).
    static func relativeLuminance(_ rgb: HexRGB) -> Double {
        func linear(_ channel: Double) -> Double {
            let clamped = UnitFraction.clamped(channel)
            return clamped <= 0.03928 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.red) + 0.7152 * linear(rgb.green) + 0.0722 * linear(rgb.blue)
    }

    /// Adjusts `rgb` toward white in dark mode or toward black in light mode when needed for crisp chart contrast.
    static func lineRGB(for rgb: HexRGB, isDark: Bool) -> HexRGB {
        let current = relativeLuminance(rgb)
        if isDark {
            guard current < darkMinimumLuminance else { return rgb }
            return blend(rgb, toward: .white) { relativeLuminance($0) >= darkMinimumLuminance }
        } else {
            guard current > lightMaximumLuminance else { return rgb }
            return blend(rgb, toward: .black) { relativeLuminance($0) <= lightMaximumLuminance }
        }
    }

    private static func blend(_ rgb: HexRGB, toward target: HexRGB, satisfies: (HexRGB) -> Bool) -> HexRGB {
        var low = 0.0
        var high = 1.0
        for _ in 0..<14 {
            let mid = (low + high) / 2
            if satisfies(rgb.mixed(with: target, amount: mid)) {
                high = mid
            } else {
                low = mid
            }
        }
        return rgb.mixed(with: target, amount: high)
    }
}

/// The usage history of one window over its current period, drawn against the even pace to its reset. Where there is
/// too little history for a line, a caption says that history is still building.
struct HistoryChartView: View {
    let window: QuotaWindow
    let history: [HistoryPoint]
    let now: Date
    /// When the window’s usage was observed: the last successful reading, or the cache’s own timestamp.
    let readingAt: Date
    let tintRGB: HexRGB
    let locale: Locale
    @Environment(\.cupoMotion) private var motion
    @Environment(\.colorScheme) private var colorScheme

    private var lineColor: Color {
        Color(rgb: HistoryChartStyle.lineRGB(for: tintRGB, isDark: colorScheme == .dark))
    }

    var body: some View {
        if let series = HistoryChartSeries.make(window: window, history: history, now: now, readingAt: readingAt) {
            let stroke = lineColor
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                chart(series, stroke: stroke)
                ChartLegend(lineColor: stroke, showsPace: series.pace != nil)
            }
        } else {
            Text("History builds up as Cupo keeps refreshing.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: AgentDetailLayout.chartHeight)
        }
    }

    private func chart(_ series: HistoryChartSeries, stroke: Color) -> some View {
        let axis = HistoryChartAxis.make(start: series.start, end: series.end, calendar: .current)
        return Chart {
            ForEach(series.points) { point in
                AreaMark(
                    x: .value("Time", point.date),
                    yStart: .value("Baseline", 0.0),
                    yEnd: .value("Used", point.usedFraction)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(colors: [stroke.opacity(0.32), stroke.opacity(0.02)], startPoint: .top, endPoint: .bottom)
                )
                LineMark(
                    x: .value("Time", point.date),
                    y: .value("Used", point.usedFraction),
                    series: .value("Series", "Usage")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(stroke)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let latest = series.points.last {
                PointMark(x: .value("Time", latest.date), y: .value("Used", latest.usedFraction))
                    .foregroundStyle(stroke)
                    .symbolSize(34)
            }
            if let pace = series.pace {
                ForEach(pace) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Even pace", point.usedFraction),
                        series: .value("Series", "Even pace")
                    )
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
            RuleMark(x: .value("Now", series.now))
                .foregroundStyle(Color.secondary.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
        .chartXScale(domain: series.start...series.end)
        .chartYScale(domain: 0.0...1.0)
        .chartXAxis {
            AxisMarks(values: axis.ticks) { value in
                // Both axes draw solid hairlines, so the dashed even-pace line is the only dashed mark on the chart.
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                // Each label is centred under its own gridline: the top-centre anchor puts the label’s middle on the tick.
                // At most eight ticks are placed, which leaves room for every label, so none is cut short with "…".
                AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                    Text(verbatim: value.as(Date.self).map { axis.label(for: $0, locale: locale, calendar: .current) } ?? "")
                }
            }
        }
        .chartYAxis {
            // Leading, as Apple’s own charts place it, which keeps the trailing edge free for the final time label.
            AxisMarks(position: .leading, values: HistoryChartAxis.percentTicks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                AxisValueLabel {
                    Text(verbatim: PercentFormatter.percent(value.as(Double.self) ?? 0))
                }
            }
        }
        .chartPlotStyle { plot in
            // Room past the last tick, so the final time label is not pressed against the edge of the card.
            plot.padding(.trailing, Theme.Spacing.m)
        }
        .frame(height: AgentDetailLayout.chartHeight)
        // The line and the area move to the new samples, so under Reduce Motion they change at once.
        .animation(motion.movement(Motion.gauge), value: series)
        .accessibilityLabel(String(localized: "Usage history"))
        .accessibilityValue(HistoryChartSummary.make(series))
    }
}

/// The key beneath the history chart: usage curve and, when drawn, the dashed even-pace reference.
private struct ChartLegend: View {
    let lineColor: Color
    let showsPace: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.xs) {
                Capsule()
                    .fill(lineColor)
                    .frame(width: 14, height: 2.5)
                    .accessibilityHidden(true)
                Text("Used")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if showsPace {
                HStack(spacing: Theme.Spacing.xs) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 1.5))
                        path.addLine(to: CGPoint(x: 18, y: 1.5))
                    }
                    .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: 18, height: 3)
                    .accessibilityHidden(true)
                    Text("Even pace to reset")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
