import SwiftUI
import CupoCore

/// The facts a provider reported, as label and value rows in one card.
struct AgentFactsCard: View {
    let facts: [UsageFact]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                if index > 0 {
                    Divider()
                }
                FactRow(fact: fact)
                    .padding(.vertical, Theme.Spacing.xs)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cupoCard()
    }
}

/// The notes the user wrote for an agent, in one card. The text is the user’s own, so it is shown verbatim.
struct AgentNotesCard: View {
    let notes: String

    var body: some View {
        Text(verbatim: notes)
            .font(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cupoCard()
    }
}

/// How the agent’s windows behave and where its numbers come from, in the footnote style beneath the content: the windows
/// first, then the data source.
struct AgentDataSourceNote: View {
    let descriptor: ProviderDescriptor

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(LocalizedStringKey(descriptor.windowsNote))
            Text(LocalizedStringKey(descriptor.dataSourceNote))
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
