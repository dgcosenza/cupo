import Foundation

/// Folds the outcome of one refresh attempt into an account’s snapshot.
public enum SnapshotReducer {
    /// A success replaces the windows, facts, source and data date with the reading’s values and keeps the
    /// previous plan and label when the reading has none. A failure keeps every value of `previous` and changes
    /// only `fetchedAt` and `status`, so stale numbers stay visible next to the error.
    public static func reduce(previous: UsageSnapshot?, accountID: UUID,
                              outcome: Result<ProviderReading, ProviderError>, now: Date) -> UsageSnapshot {
        switch outcome {
        case .success(let reading):
            return UsageSnapshot(
                accountID: accountID,
                fetchedAt: now,
                lastSuccessAt: now,
                dataAsOf: reading.dataAsOf,
                status: .ok,
                source: reading.source,
                planName: nonEmpty(reading.planName) ?? previous?.planName,
                accountLabel: nonEmpty(reading.accountLabel) ?? previous?.accountLabel,
                windows: reading.windows,
                facts: reading.facts
            )
        case .failure(let error):
            let status = SnapshotStatus(error)
            guard var kept = previous else {
                // No reading has ever succeeded, so there is nothing to keep. The source names the
                // path the attempt took; no data is shown with it.
                return UsageSnapshot(accountID: accountID, fetchedAt: now, status: status, source: .liveAPI)
            }
            kept.accountID = accountID
            kept.fetchedAt = now
            kept.status = status
            return kept
        }
    }

    /// The value when it contains something other than whitespace, otherwise `nil`.
    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }
}
