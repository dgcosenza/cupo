import Foundation

extension AppModel {
    /// The sleep between two scheduling passes may run late by this much, so that macOS can run the scheduler together with
    /// other timers instead of waking the Mac for Cupo alone (E4.3). A third of the tick keeps the passes close to their time.
    static func schedulerTolerance(for tick: TimeInterval) -> TimeInterval {
        max(tick, 0.001) / 3
    }

    /// Makes the scheduler run exactly when it has work: a start was requested, the data folder is this copy’s and at least one
    /// account is enabled. Otherwise no scheduling task is alive and no timer is armed (E4.3). It is called whenever the accounts
    /// change and when a start or a stop happens, so a change that enables an account starts the scheduler at once.
    func reconcileScheduler() {
        let shouldRun = isSchedulingRequested && !isDataFolderInUse && accounts.contains { $0.isEnabled }
        guard shouldRun else {
            schedulerTask?.cancel()
            schedulerTask = nil
            return
        }
        if schedulerTask == nil {
            schedulerTask = makeSchedulerTask()
        }
    }

    /// The loop of the scheduler: a pass that starts every due refresh, then a sleep of one tick. The loop ends when it is cancelled
    /// or when no account is enabled, and clears its own reference then, so that the next change can start a new one. The loop holds
    /// the model only for the pass itself, never across the sleep, so a model that is waiting for its next pass is not kept alive.
    private func makeSchedulerTask() -> Task<Void, Never> {
        Task { [weak self] in
            while !Task.isCancelled, let tick = self?.runSchedulingPass() {
                try? await Task.sleep(for: .seconds(tick), tolerance: .seconds(AppModel.schedulerTolerance(for: tick)))
            }
        }
    }

    /// One scheduling pass: starts every due refresh and returns the sleep before the next pass. Returns `nil` when no account is
    /// enabled, which ends the loop.
    private func runSchedulingPass() -> TimeInterval? {
        startDueRefreshes()
        guard accounts.contains(where: \.isEnabled) else {
            schedulerTask = nil
            return nil
        }
        return max(tickInterval, 0.001)
    }
}
