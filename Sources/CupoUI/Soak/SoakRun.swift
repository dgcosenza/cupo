#if DEBUG
import Foundation
import CupoCore

/// The soak run of `--soak <seconds>`, for debug builds in demo mode. For its length every enabled agent is refreshed once
/// a second, and the main window moves in turn through the Overview, each agent’s detail and the Add Agent gallery. Then
/// the run ends and nothing else is scheduled, so the app goes idle. Its purpose is a measurement: a leak or a growth shows
/// up as memory that does not return to its level when the run is over. It reads and writes no file.
@MainActor
public enum SoakRun {
    /// How long the window stays on each screen before the run moves on.
    static let dwell: Duration = .seconds(4)
    /// How long the Add Agent gallery stays open before the run closes it.
    static let galleryHold: Duration = .seconds(2)

    /// Starts the run for `seconds`. The returned task finishes with the run.
    @discardableResult
    public static func start(model: AppModel, router: AppRouter, seconds: Double) -> Task<Void, Never> {
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(Int(seconds * 1_000)))
        let refresher = Task { @MainActor in
            while ContinuousClock.now < deadline, !Task.isCancelled {
                for account in model.accounts where account.isEnabled {
                    await model.refresh(id: account.id, userInitiated: false)
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        return Task { @MainActor in
            var step = 0
            while ContinuousClock.now < deadline, !Task.isCancelled {
                show(step: step, model: model, router: router)
                step += 1
                try? await Task.sleep(for: dwell)
            }
            refresher.cancel()
            router.selection = .overview
        }
    }

    /// The screen of step `step`, which cycles through the Overview, each enabled agent’s detail and the gallery.
    private static func show(step: Int, model: AppModel, router: AppRouter) {
        let agentIDs = model.accounts.filter(\.isEnabled).map(\.id)
        // One screen per agent, the Overview and the gallery: the cycle repeats after the last of them.
        let screens = agentIDs.count + 2
        let index = step % screens
        if index == 0 {
            router.selection = .overview
        } else if index <= agentIDs.count {
            router.showAgent(agentIDs[index - 1])
        } else {
            router.presentAdd()
            Task { @MainActor in
                try? await Task.sleep(for: galleryHold)
                if router.editor == .add {
                    router.editor = nil
                }
            }
        }
    }
}
#endif
