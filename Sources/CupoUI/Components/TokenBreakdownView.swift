import SwiftUI
import CupoCore

/// The four token counts of a window, as the detail shows them under "Tokens on this Mac". The counts are compact
/// (`TokenFormatter`), and each label says what the count is: the cache is named, so a large re-read figure is not
/// mistaken for work done.
enum TokenBreakdownRows {
    /// The rows of `window` at `now`, in the order input, output, written to cache, re-read from cache, or `nil` when the
    /// window has no breakdown. As for the token line, a disabled window and a window without a current reading have none:
    /// their usage does not describe the present, and a window whose reset has passed belongs to an earlier period.
    static func rows(for window: QuotaWindow, now: Date) -> [UsageFact]? {
        let shown = window.projected(at: now)
        guard shown.hasCurrentReading, !shown.isDisabled, let tally = shown.tokenBreakdown else { return nil }
        return [
            UsageFact(label: "Input", value: TokenFormatter.string(tally.input)),
            UsageFact(label: "Output", value: TokenFormatter.string(tally.output)),
            UsageFact(label: "Written to cache", value: TokenFormatter.string(tally.cacheWrite)),
            UsageFact(label: "Re-read from cache", value: TokenFormatter.string(tally.cacheRead)),
        ]
    }
}

/// The token breakdown of a window: a small heading, then one label and value row per count, in the row style of the
/// facts the detail lists.
struct TokenBreakdownBlock: View {
    let rows: [UsageFact]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Tokens on this Mac")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    FactRow(fact: row)
                }
            }
            .font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}
