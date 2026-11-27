import SwiftUI
import CupoCore

/// Supplies the presentation of a window at the current moment. A window whose countdown is running gets a timeline
/// that ticks when the countdown changes; any other window is drawn once from `now`, because nothing in its text
/// depends on the clock.
struct LiveWindowPresentation<Content: View>: View {
    let window: QuotaWindow
    let mode: UsageDisplayMode
    /// The locale every clock time is written with, from the user’s clock setting.
    let locale: Locale
    /// The clock of the model, used when no timeline runs.
    let now: Date
    @ViewBuilder let content: (WindowPresentation) -> Content

    var body: some View {
        if WindowPresentation.drivesCountdown(window), let resetsAt = window.resetsAt {
            // The ticks follow the rounded reset, the instant the countdown and the clock time are written from (E4.6).
            let target = ResetInstant.rounded(resetsAt)
            TimelineView(CountdownSchedule(target: target)) { context in
                content(WindowPresentation(window: window, mode: mode, locale: locale, now: context.date))
            }
            // A moved reset time starts a new schedule from now, rather than continuing the old one’s ticks.
            .id(target)
        } else {
            content(WindowPresentation(window: window, mode: mode, locale: locale, now: now))
        }
    }
}
