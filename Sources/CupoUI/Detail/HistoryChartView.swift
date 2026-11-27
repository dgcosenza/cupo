import Charts
import SwiftUI
import CupoCore

/// The usage history of one window over its current period, drawn against the even pace to its reset. Where there is
/// too little history for a line, a caption says that history is still building.
struct HistoryChartView: View {
    let window: QuotaWindow
    let history: [HistoryPoint]
    let now: Date
    /// When the window’s usage was observed: the last successful reading, or the cache’s own timestamp.
    let readingAt: Date
    let tint: Color
    let locale: Locale
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        if let series = HistoryChartSeries.make(window: window, history: history, now: now, readingAt: readingAt) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                chart(series)
                // The dashed line means nothing without a name, so it is named beneath the chart whenever it is drawn.
                if series.pace != nil {
                    PaceLegend()
                }
            }
        } else {
            Text("History builds up as Cupo keeps refreshing.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: AgentDetailLayout.chartHeight)
        }
    }

    private func chart(_ series: HistoryChartSeries) -> some View {
        let axis = HistoryChartAxis.make(start: series.start, end: series.end, calendar: .current)
        return Chart {
            ForEach(series.points) { point in
                AreaMark(x: .value("Time", point.date), y: .value("Used", point.usedFraction))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0)], startPoint: .top, endPoint: .bottom)
                    )
                LineMark(x: .value("Time", point.date), y: .value("Used", point.usedFraction))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(tint)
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

/// The key to the dashed line: a short sample of it and its name.
private struct PaceLegend: View {
    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1))
                path.addLine(to: CGPoint(x: 18, y: 1))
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
