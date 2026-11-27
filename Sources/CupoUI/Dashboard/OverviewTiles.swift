import SwiftUI
import CupoCore

/// The three summary tiles of the Overview, sharing the row equally: how many agents are tracked, how many need
/// attention, and when the next window resets.
struct OverviewTiles: View {
    let summary: OverviewSummary
    @Environment(\.cupoMotion) private var motion
    /// `true` while the “what needs attention” sheet is shown.
    @State private var showingAttention = false

    var body: some View {
        SummaryTilesLayout(spacing: Theme.gridGutter) {
            StatTile(title: "Tracking") {
                Text(verbatim: OverviewText.agentCount(summary.trackedCount))
                    .font(StatTileStyle.valueFont)
                    .monospacedDigit()
                    .contentTransition(motion.allowsMovement ? .numericText() : .identity)
            }
            attentionTile
            StatTile(title: "Next reset") {
                nextResetValue
            }
        }
        .sheet(isPresented: $showingAttention) {
            AttentionSheet(items: summary.attentionItems)
        }
    }

    /// A real button when there is something to show, so it can be reached with the keyboard and announced as a button,
    /// and a plain tile when the count is zero.
    @ViewBuilder
    private var attentionTile: some View {
        if summary.attentionCount > 0 {
            Button {
                showingAttention = true
            } label: {
                StatTile(title: "Need attention") {
                    attentionValue
                }
            }
            .buttonStyle(.plain)
            .help("Show the agents and windows that need attention")
            .accessibilityHint("Shows the agents and windows that need attention")
        } else {
            StatTile(title: "Need attention") {
                attentionValue
            }
        }
    }

    /// The count, with an orange dot in front of it when the count is not zero.
    private var attentionValue: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
            if summary.attentionCount > 0 {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 8, height: 8)
            }
            Text(verbatim: "\(summary.attentionCount)")
                .font(StatTileStyle.valueFont)
                .monospacedDigit()
                .contentTransition(motion.allowsMovement ? .numericText() : .identity)
        }
    }

    /// The countdown to the next reset, with the window it belongs to beneath it.
    @ViewBuilder
    private var nextResetValue: some View {
        if let next = summary.nextReset {
            VStack(alignment: .leading, spacing: 0) {
                // The countdown runs to the reset’s nearest minute, the instant the clock time of the reset shows (E4.6).
                CountdownText(to: ResetInstant.rounded(next.date))
                    .font(StatTileStyle.valueFont)
                // Up to two lines, as DESIGN allows: a long agent name is wrapped rather than cut in the middle of a word.
                Text(verbatim: OverviewText.nextResetDetail(accountName: next.accountName, windowTitle: next.windowTitle))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text("None")
                    .font(StatTileStyle.valueFont)
                Text("No window is in use")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The type used by every value in the summary row.
enum StatTileStyle {
    static let valueFont = Font.system(.title3, design: .rounded, weight: .semibold)
}

/// The sheet that opens from the “Need attention” tile: one row per account or window that needs attention.
struct AttentionSheet: View {
    let items: [OverviewSummary.AttentionItem]
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Text("Needs attention")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            List(items) { item in
                Button {
                    router.showAgent(item.accountID)
                    dismiss()
                } label: {
                    HStack(spacing: Theme.Spacing.s) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.accountName)
                                .font(.body.weight(.semibold))
                            if let window = item.windowTitle {
                                Text(verbatim: window)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Text(verbatim: item.reason)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: Theme.Spacing.xs)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, Theme.Spacing.xxs)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show \(item.accountName)")
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(minWidth: 420, minHeight: 280)
    }
}

/// A small card in the summary row: a caption above its value.
struct StatTile<Value: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            value
        }
        // The tile takes the width and the height its row gives it, so the three cards are the same size.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cupoCard(padding: Theme.Spacing.s)
        .accessibilityElement(children: .combine)
    }
}

/// Lays the three summary tiles in one row: equal widths, and the height of the tallest tile, so the cards line up
/// however long an agent or window name is.
struct SummaryTilesLayout: Layout {
    var spacing: CGFloat = Theme.gridGutter

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width ?? Self.naturalWidth(of: subviews, spacing: spacing)
        let tileWidth = max(0, (width - spacing * CGFloat(subviews.count - 1)) / CGFloat(subviews.count))
        let height = subviews
            .map { $0.sizeThatFits(ProposedViewSize(width: tileWidth, height: nil)).height }
            .max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let count = CGFloat(subviews.count)
        let tileWidth = max(0, (bounds.width - spacing * (count - 1)) / count)
        var x = bounds.minX
        for subview in subviews {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY),
                proposal: ProposedViewSize(width: tileWidth, height: bounds.height)
            )
            x += tileWidth + spacing
        }
    }

    /// The width the row would need with no proposal, used only when the parent cannot offer one.
    private static func naturalWidth(of subviews: Subviews, spacing: CGFloat) -> CGFloat {
        subviews
            .map { $0.sizeThatFits(.unspecified).width }
            .reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1))
    }
}
