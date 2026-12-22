import SwiftUI
import CupoCore

/// The agents a discovery found, in two groups: "Read automatically" and "Tracked by hand". Every row has a check box, and
/// every agent starts ticked. Nothing is added until the sheet's button is pressed: the list only records what is unticked.
struct AgentDiscoveryList: View {
    /// The agents to show, in the order of `AgentDiscoveryRules.groups`.
    let agents: [DiscoveredAgent]
    /// The identifiers of the agents the user unticked. Every other agent is chosen.
    @Binding var unticked: Set<String>

    var body: some View {
        let groups = AgentDiscoveryRules.groups(agents)
        ScrollView {
            discovery(groups)
        }
        .frame(maxHeight: 320)
        .background(
            RoundedRectangle(cornerRadius: Theme.insetCornerRadius, style: .continuous)
                .fill(.quaternary)
        )
    }

    private func discovery(_ groups: (readAutomatically: [DiscoveredAgent], trackedByHand: [DiscoveredAgent])) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if !groups.readAutomatically.isEmpty {
                group("Read automatically", agents: groups.readAutomatically, firstIndex: 0)
            }
            if !groups.trackedByHand.isEmpty {
                group("Tracked by hand", agents: groups.trackedByHand, firstIndex: groups.readAutomatically.count)
            }
        }
        .padding(Theme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A group's heading and its rows. `firstIndex` is the row's place in the whole list, which sets when it appears.
    private func group(_ title: LocalizedStringKey, agents: [DiscoveredAgent], firstIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(agents.enumerated()), id: \.element.id) { offset, agent in
                DiscoveryRow(
                    agent: agent,
                    isChosen: !unticked.contains(agent.id),
                    index: firstIndex + offset
                ) {
                    toggle(agent.id)
                }
            }
        }
    }

    /// Ticks or unticks one agent.
    private func toggle(_ id: String) {
        if unticked.contains(id) {
            unticked.remove(id)
        } else {
            unticked.insert(id)
        }
    }
}

/// One discovered agent: a check box, its icon, its name and the sentence that says what was found. A tool tracked by hand
/// also shows what it tracks. The whole row is a button that ticks or unticks it.
private struct DiscoveryRow: View {
    let agent: DiscoveredAgent
    let isChosen: Bool
    /// The row’s place in the list, which sets when it appears.
    let index: Int
    let onToggle: () -> Void
    @State private var isShown = false
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        Button(action: onToggle) {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                Image(systemName: isChosen ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(isChosen ? Color.green : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .cupoSymbolEffect(.success, trigger: isChosen)
                    .accessibilityHidden(true)
                icon
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(LocalizedStringKey(agent.displayName))
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Text(LocalizedStringKey(agent.detail))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let summary {
                        Text(LocalizedStringKey(summary))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Spacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(CupoRowButtonStyle())
        .accessibilityValue(isChosen ? Text("Selected") : Text("Not selected"))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .opacity(isShown ? 1 : 0)
        .offset(y: isShown || !motion.allowsMovement ? 0 : 6)
        .onAppear {
            withAnimation(motion.animation(Motion.appear)?.delay(Motion.stagger(index: index))) {
                isShown = true
            }
        }
    }

    /// The agent’s icon at the size of a row: the provider’s, or the template’s for a tool tracked by hand.
    @ViewBuilder
    private var icon: some View {
        switch agent.source {
        case .provider(let kind):
            ProviderIconView(kind: kind, size: 28)
        case .template(let template):
            ProviderIconView(template: template, size: 28)
        }
    }

    /// The template’s one-line summary, shown only for a tool tracked by hand.
    private var summary: String? {
        if case .template(let template) = agent.source { return template.summary }
        return nil
    }
}
