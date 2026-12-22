import SwiftUI
import CupoCore

/// The menu bar item: the gauge of the most constrained window, with its percentage when the settings show one. It is
/// recomputed whenever the model changes, and again at each reset of a window, so that a reset that passes shows up on its own.
public struct MenuBarLabelView: View {
    @Environment(AppModel.self) private var model
    /// The moment the gauge is read at. It moves at a reset, and only then: nothing else in the gauge depends on the clock.
    /// A `TimelineView` in the label was tried first, but it kept the main window from opening at launch.
    @State private var now = Date()

    public init() {}

    public var body: some View {
        // The observed values are read in this body, so a change to any of them redraws the label.
        let settings = model.settings
        let snapshots = model.snapshots
        let nextReset = ResetWakeUp.next(after: now, snapshots: snapshots)
        MenuBarLabelContent(
            summary: MenuBarSummary.make(accounts: model.accounts, snapshots: ManualWindowNote.currentOnly(snapshots),
                                         settings: settings, now: now),
            mode: settings.displayMode
        )
        // A change of the next reset starts a new wait. When the wait ends, the gauge is read again at that moment.
        .task(id: nextReset) {
            guard let nextReset else { return }
            await ResetWakeUp.sleep(until: nextReset)
            // A wait that a newer reset time replaced ends early, and must not read the gauge again for the old reset.
            guard !Task.isCancelled else { return }
            now = Date()
        }
    }
}

/// The gauge image followed by the percentage, drawn from a summary that is already decided.
private struct MenuBarLabelContent: View {
    let summary: MenuBarSummary
    let mode: UsageDisplayMode

    var body: some View {
        let description = MenuBarLabelPresentation.accessibilityLabel(for: summary, mode: mode)
        HStack(spacing: Theme.Spacing.xxs) {
            Image(nsImage: MenuBarGaugeImage.make(
                usedFraction: MenuBarGaugeGeometry.fillFraction(usedFraction: summary.usedFraction, mode: mode)
            ))
                .renderingMode(.template)
            if let text = summary.text {
                Text(verbatim: text)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
        .help(description)
    }
}
