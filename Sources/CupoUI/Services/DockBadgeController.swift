import Foundation
import Observation
import CupoCore

/// Keeps the Dock icon’s badge equal to the most constrained window’s percentage while the setting is on. It is set again
/// whenever the agents, their readings or the settings change, and again at each reset of a window, so that a window that
/// resets shows as fresh without any change to the model.
@MainActor
public final class DockBadgeController {
    private let model: AppModel
    private var isStarted = false
    /// The read that waits for the next reset of a window, which changes the badge without any change to the model.
    private var resetRead: Task<Void, Never>?

    /// - Parameter model: the model whose windows the badge describes.
    public init(model: AppModel) {
        self.model = model
    }

    /// Sets the badge now and keeps it current. Starting an already started controller changes nothing.
    public func start() {
        guard !isStarted else { return }
        isStarted = true
        refresh()
    }

    /// The badge text last written to the Dock, and whether any was written yet. The Dock is written only when the text
    /// changes, so a read that finds the same badge does not touch the Dock at all.
    private var shownLabel: String?
    private var hasShownLabel = false

    /// Sets the badge from the model’s state, and watches the state it read so that the next change sets it again. It also
    /// waits for the next reset among the windows, the only moment at which a window’s figure changes without a change to
    /// the model.
    private func refresh() {
        var label: String?
        var nextReset: Date?
        withObservationTracking {
            let now = model.now
            let summary = MenuBarSummary.make(
                accounts: model.accounts,
                snapshots: ManualWindowNote.currentOnly(model.snapshots),
                settings: DockBadge.summarySettings(model.settings),
                now: now
            )
            label = DockBadge.label(for: summary, showsBadge: model.settings.showDockBadge)
            nextReset = ResetWakeUp.next(after: now, snapshots: model.snapshots)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refresh()
            }
        }
        // The wait is needed only while the badge shows; a change of the setting refreshes the badge and its wait at once.
        scheduleResetRead(at: DockBadge.resetReadTime(showsBadge: model.settings.showDockBadge, nextReset: nextReset))
        guard !hasShownLabel || label != shownLabel else { return }
        hasShownLabel = true
        shownLabel = label
        DockIconService.applyBadge(label)
    }

    /// Reads the badge again at `date`, which is the next reset, and replaces the wait that was pending before.
    private func scheduleResetRead(at date: Date?) {
        resetRead?.cancel()
        resetRead = nil
        guard let date else { return }
        resetRead = Task { @MainActor [weak self] in
            await ResetWakeUp.sleep(until: date)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}
