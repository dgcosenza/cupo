import Foundation

/// One window that a token count was taken for: the period it belongs to and the interval it counted (E4.2). A count is written
/// into a snapshot only while the snapshot still has a current window with the same identifier and reset time.
struct TokenCountTarget: Sendable, Equatable {
    let windowID: String
    let resetsAt: Date?
    let interval: DateInterval
}

extension AppModel {
    /// The reading with the token figures of each window that has a known start, counted from the agent’s local logs.
    ///
    /// A window that counts (not disabled, with a current reading) and has a start is counted over `[start, now]`. Its
    /// `tokensUsed` is the count, and its `estimatedTokensLeft` is the proportional estimate (see `TokenEstimate`).
    /// Counting never fails: when it is not ready within `tokenCountingDeadline`, or has nothing to report, the reading is
    /// returned unchanged. Demo mode and agents without a token reader are never counted.
    func withTokenFigures(_ reading: ProviderReading, for account: AgentAccount) async -> ProviderReading {
        guard !isDemo, let reader = tokenLogs.reader(for: account.provider) else { return reading }
        let epoch = (tokenFigureEpoch[account.id] ?? 0) + 1
        tokenFigureEpoch[account.id] = epoch
        pendingTokenFigures[account.id] = nil
        catchUpCounts.removeValue(forKey: account.id)?.cancel()
        catchUpEpoch[account.id] = nil
        let time = now
        var counted: [(index: Int, target: TokenCountTarget)] = []
        for (index, window) in reading.windows.enumerated() where WindowRanking.reportsUsage(window) {
            guard let start = window.startsAt, start <= time else { continue }
            let target = TokenCountTarget(windowID: window.id, resetsAt: window.resetsAt,
                                          interval: DateInterval(start: start, end: time))
            counted.append((index, target))
        }
        guard !counted.isEmpty,
              let tallies = await countTokens(for: account, reader: reader, targets: counted.map(\.target), epoch: epoch),
              tallies.count == counted.count else {
            return reading
        }
        var result = reading
        for (entry, tally) in zip(counted, tallies) {
            TokenFigures.apply(tally, to: &result.windows[entry.index])
        }
        return result
    }

    /// The ledger’s tallies for `targets`, or `nil` when they are not ready within `tokenCountingDeadline` or the caller is
    /// cancelled. The count itself is neither cancelled nor awaited beyond the deadline: it finishes in the ledger, so the next
    /// refresh resumes from its progress. A count that leaves a backlog starts the catch-up count of the account (E4.2).
    private func countTokens(for account: AgentAccount, reader: any TokenLogReader,
                             targets: [TokenCountTarget], epoch: UInt64) async -> [TokenTally]? {
        let counter = tokenLedger
        let intervals = targets.map(\.interval)
        let outcome = CompletionGate<[TokenTally]?>()
        Task { [weak self] in
            let result = await counter.count(for: account, reader: reader, intervals: intervals)
            if case .ready(let tallies) = result {
                outcome.resolve(tallies)
            } else {
                outcome.resolve(nil)
                if result == .backlog {
                    self?.startCatchUp(for: account, reader: reader, targets: targets, epoch: epoch)
                }
            }
        }
        let deadline = Task {
            do {
                try await Task.sleep(for: self.tokenCountingDeadline)
            } catch {
                return
            }
            outcome.resolve(nil)
        }
        let result = await withTaskCancellationHandler {
            await outcome.wait()
        } onCancel: {
            outcome.resolve(nil)
        }
        deadline.cancel()
        return result
    }
}
