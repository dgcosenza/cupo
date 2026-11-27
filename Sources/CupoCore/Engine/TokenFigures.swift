import Foundation

/// Writes the figures of one token count into a window (E4.5). `tokensUsed` is the fresh count (input, output and cache
/// writes): cache reads only re-count context that the window did not process anew, and they would dwarf the work done
/// in it. `tokenBreakdown` keeps all four counts for the detail view, and the estimate of the tokens left extrapolates
/// from the fresh count alone.
enum TokenFigures {
    /// Sets `tokensUsed`, `tokenBreakdown` and `estimatedTokensLeft` of `window` from `tally`.
    static func apply(_ tally: TokenTally, to window: inout QuotaWindow) {
        window.tokensUsed = tally.fresh
        window.tokenBreakdown = tally
        window.estimatedTokensLeft = TokenEstimate.tokensLeft(tokensUsed: tally.fresh, usedFraction: window.usedFraction)
    }

    /// `snapshot` with the figures of each count written into the window of its target, where the window still is a current
    /// window of the period the count belongs to. `nil` when the counts and targets differ in number or no window matches.
    static func applying(_ targets: [TokenCountTarget], _ tallies: [TokenTally], to snapshot: UsageSnapshot) -> UsageSnapshot? {
        guard tallies.count == targets.count else { return nil }
        var result = snapshot
        var changed = false
        for (target, tally) in zip(targets, tallies) {
            guard let index = result.windows.firstIndex(where: {
                $0.id == target.windowID && resetInstantsMatch($0.resetsAt, target.resetsAt) && $0.hasCurrentReading
            }) else {
                continue
            }
            apply(tally, to: &result.windows[index])
            changed = true
        }
        return changed ? result : nil
    }

    /// The same minute is the same reset, as it is for the interface and for history sampling. A relative provider reset
    /// carries the sub-second part of the reading that computed it, which may differ by milliseconds from the target's.
    private static func resetInstantsMatch(_ first: Date?, _ second: Date?) -> Bool {
        switch (first, second) {
        case (nil, nil):
            return true
        case let (first?, second?):
            return ResetInstant.rounded(first) == ResetInstant.rounded(second)
        default:
            return false
        }
    }
}
