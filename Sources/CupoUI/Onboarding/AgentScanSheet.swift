import SwiftUI
import CupoCore

/// The sheet of "Scan for Agents…" and "Scan This Mac": it looks for the agents on this Mac that have no account and asks
/// before it adds any of them. Detection only checks what is installed; nothing is opened, read or run beyond that.
public struct AgentScanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    /// The result of the detection, or `nil` while it runs.
    @State private var outcome: AgentScanOutcome?
    /// The identifiers of the agents the user unticked. Every found agent starts ticked.
    @State private var unticked: Set<String> = []

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            header
            content
            buttons
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 480)
        .task {
            outcome = AgentDiscoveryRules.scanOutcome(await scannedAgents())
        }
        .onExitCommand {
            close()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Agents on This Mac")
                .font(.title2.weight(.semibold))
            if case .some(.found) = outcome {
                Text("Choose the agents to track. Cupo adds nothing until you do.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch outcome {
        case .none:
            HStack(spacing: Theme.Spacing.s) {
                ProgressView()
                    .controlSize(.small)
                Text("Looking for agents on this Mac…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        case .some(.found(let agents)):
            AgentDiscoveryList(agents: agents, unticked: $unticked)
        case .some(.alreadyTracked):
            Text("Every agent Cupo recognizes on this Mac is already tracked.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch outcome {
        case .none:
            HStack {
                Spacer()
                Button("Cancel") {
                    close()
                }
                .keyboardShortcut(.cancelAction)
            }
        case .some(.found(let agents)):
            let chosen = AgentDiscoveryRules.chosen(agents, unticked: unticked)
            HStack {
                Spacer()
                Button("Cancel") {
                    close()
                }
                .keyboardShortcut(.cancelAction)
                Button(AgentDiscoveryRules.addTitle(count: chosen.count)) {
                    model.addDiscoveredAgents(chosen)
                    close()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        case .some(.alreadyTracked):
            HStack {
                Spacer()
                Button("Done") {
                    close()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    /// Closes the sheet. Nothing is added by closing it.
    private func close() {
        router.isScanPresented = false
    }

    /// The agents this scan finds. Demo mode looks at nothing on this Mac, so it shows the agents its demo scan was given, which
    /// the model holds as its pending question.
    private func scannedAgents() async -> [DiscoveredAgent] {
        model.isDemo ? model.pendingDiscovery : await model.discoverAgents(.everything)
    }
}
