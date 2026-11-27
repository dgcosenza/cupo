import Foundation
import CupoCore

/// The line under an agent’s name on its card: where the numbers come from and how old they are. The rule is
/// tested directly, so the card only displays its result.
enum AgentSubtitle {
    /// The subtitle at `now`. A paused agent reads "Paused". A failed refresh reads when the last good reading was taken.
    /// A reading from outside the provider names its source; a live reading reads the vendor and its age.
    static func make(vendor: String, isEnabled: Bool, snapshot: UsageSnapshot?, now: Date) -> String {
        guard isEnabled else { return String(localized: "Paused") }
        guard let snapshot else { return vendor }
        if !snapshot.status.isOK {
            guard let lastSuccess = snapshot.lastSuccessAt else {
                return String(localized: "\(vendor) · No reading yet")
            }
            return String(localized: "\(vendor) · Last updated \(AgeFormatter.string(since: lastSuccess, now: now))")
        }
        switch snapshot.source {
        case .localCache:
            guard let asOf = snapshot.effectiveDataDate else {
                return String(localized: "From the app’s local cache")
            }
            return String(localized: "From the app’s local cache · as of \(AgeFormatter.string(since: asOf, now: now))")
        case .manual:
            // The provider's data time is the moment the usage was last entered, so its age says how current the figures are.
            guard let enteredAt = snapshot.dataAsOf else {
                return String(localized: "Entered by you")
            }
            return String(localized: "Entered by you · \(AgeFormatter.string(since: enteredAt, now: now))")
        case .demo:
            return String(localized: "Demo data")
        case .liveAPI, .cliBridge:
            let updated = snapshot.lastSuccessAt ?? snapshot.fetchedAt
            return String(localized: "\(vendor) · Updated \(AgeFormatter.string(since: updated, now: now))")
        }
    }
}

/// The hint under a status banner: the provider’s sign-in instruction, and only for a sign-in problem.
enum AgentStatusHint {
    static func make(for status: SnapshotStatus, descriptor: ProviderDescriptor) -> String? {
        guard case .needsAuthentication = status, !descriptor.signInHint.isEmpty else { return nil }
        return descriptor.signInHint
    }
}
