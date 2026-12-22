import Foundation

extension AppModel {
    /// The most ledger calls one catch-up count makes. A backlog that is still there after them waits for the next refresh,
    /// which counts again (E4.2).
    static let maximumCatchUpCalls = 200

    /// Starts the catch-up count of `account`, unless one already runs for it, the account is gone or disabled, a newer
    /// reading has already superseded `epoch`, or the app is quitting. It is one background task of utility priority per
    /// account at most. It reads the agent’s logs only: no provider is asked (E4.2).
    func startCatchUp(for account: AgentAccount, reader: any TokenLogReader, targets: [TokenCountTarget],
                      epoch: UInt64? = nil) {
        let id = account.id
        guard !isTerminating, self.account(id: id)?.isEnabled == true else { return }
        let currentEpoch = tokenFigureEpoch[id] ?? 0
        let activeEpoch = epoch ?? currentEpoch
        guard activeEpoch == currentEpoch else { return }
        if let existing = catchUpCounts[id], !existing.isCancelled { return }
        catchUpEpoch[id] = activeEpoch
        catchUpCounts[id] = Task(priority: .utility) { [weak self] in
            await self?.runCatchUp(accountID: id, reader: reader, targets: targets, startedEpoch: activeEpoch)
            guard let self, self.catchUpEpoch[id] == activeEpoch else { return }
            self.catchUpCounts[id] = nil
            self.catchUpEpoch[id] = nil
        }
    }

    /// The loop of one catch-up count. It counts again, yielding between the calls, until the logs have no backlog, the account
    /// is deleted or disabled, the app is quitting, or `maximumCatchUpCalls` calls have been made. A count without a backlog is
    /// written into the snapshot.
    func runCatchUp(accountID: UUID, reader: any TokenLogReader, targets: [TokenCountTarget],
                    startedEpoch: UInt64? = nil) async {
        await beforeCatchUp?(accountID)
        let intervals = targets.map(\.interval)
        for _ in 0..<Self.maximumCatchUpCalls {
            guard !Task.isCancelled, !isTerminating, let target = account(id: accountID), target.isEnabled else { return }
            if let startedEpoch, tokenFigureEpoch[accountID] != startedEpoch { return }
            switch await tokenLedger.count(for: target, reader: reader, intervals: intervals) {
            case .backlog:
                await Task.yield()
            case .ready(let tallies):
                guard !Task.isCancelled, !isTerminating, account(id: accountID)?.isEnabled == true else { return }
                if let startedEpoch, tokenFigureEpoch[accountID] != startedEpoch { return }
                writeTokenFigures(accountID: accountID, targets: targets, tallies: tallies)
                return
            case .unavailable:
                return
            }
        }
    }

    /// Writes the figures of a finished count into the account’s snapshot and saves it. A figure goes only to a window that the
    /// snapshot still has as a current window of the same period: a window that has reset since the count, or that is gone, keeps
    /// no figure from it. Nothing is read from a provider. While a refresh of the account is in flight, the snapshot it will store
    /// replaces the current one, so the figures wait for that snapshot instead (see `completeAttempt`).
    func writeTokenFigures(accountID: UUID, targets: [TokenCountTarget], tallies: [TokenTally]) {
        guard attemptTokens[accountID] == nil else {
            pendingTokenFigures[accountID] = PendingTokenFigures(targets: targets, tallies: tallies)
            return
        }
        guard let snapshot = snapshots[accountID],
              let figured = TokenFigures.applying(targets, tallies, to: snapshot) else {
            return
        }
        setSnapshot(figured)
        persistSnapshots()
    }
}

/// The figures of one finished count, waiting for the snapshot of the refresh that was in flight when the count finished (E4.2).
struct PendingTokenFigures: Sendable, Equatable {
    let targets: [TokenCountTarget]
    let tallies: [TokenTally]
}
