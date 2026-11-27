import SwiftUI
import CupoCore

/// The sheet that offers the agents this version can track and that the user was not yet offered: an update added them,
/// and they are set up on this Mac. Every offered agent starts ticked. "Not Now" declines the whole offer, and so does
/// closing the sheet.
public struct NewAgentsSheet: View {
    @Environment(AppModel.self) private var model
    /// The offered agents, kept from the moment the sheet opened: the model empties its question on the answer, and the
    /// list must not change while the sheet closes.
    @State private var offered: [DiscoveredAgent]
    /// The identifiers of the agents the user unticked. Every offered agent starts ticked.
    @State private var unticked: Set<String> = []

    /// - Parameter offered: the agents the model holds for the question, which the caller takes from `pendingDiscovery`.
    public init(offered: [DiscoveredAgent]) {
        _offered = State(initialValue: offered)
    }

    public var body: some View {
        let chosen = AgentDiscoveryRules.chosen(offered, unticked: unticked)
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            header
            AgentDiscoveryList(agents: offered, unticked: $unticked)
            buttons(chosen: chosen)
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 480)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("New Agents Found")
                .font(.title2.weight(.semibold))
            Text("This version of Cupo can track these agents, and they are set up on this Mac.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Not Now declines the offer; Add adds the ticked agents. Add is disabled while nothing is ticked.
    private func buttons(chosen: [DiscoveredAgent]) -> some View {
        HStack {
            Spacer()
            Button("Not Now") {
                model.dismissPendingDiscovery()
            }
            .keyboardShortcut(.cancelAction)
            Button(AgentDiscoveryRules.addTitle(count: chosen.count)) {
                model.addDiscoveredAgents(chosen)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(chosen.isEmpty)
        }
    }
}
