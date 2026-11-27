import SwiftUI
import CupoCore

/// The sheet shown on first launch: the agents Cupo found on this Mac, which the user chooses to track; how Cupo treats
/// sign-ins and notifications; and how to start. Nothing is added, and no provider is asked, before a button is pressed.
public struct WelcomeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    /// The agents found when the sheet opened. Kept here, so the list does not empty while the sheet closes after an answer.
    @State private var found: [DiscoveredAgent]
    /// The identifiers of the agents the user unticked. Every found agent starts ticked.
    @State private var unticked: Set<String> = []
    /// Set by "Add an Agent…". The editor opens when this sheet has closed, because SwiftUI cannot present two sheets at once.
    @State private var opensAddEditorOnClose = false

    /// - Parameter found: the agents the first-launch discovery found, which the caller takes from `pendingDiscovery`.
    public init(found: [DiscoveredAgent]) {
        _found = State(initialValue: found)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            header
            discovery
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                FeatureLine(
                    systemImage: "lock.shield",
                    text: "Your sign-in tokens stay on this Mac. Cupo uses them only to ask each provider for your own usage."
                )
                FeatureLine(
                    systemImage: "menubar.rectangle",
                    text: "The menu bar shows the window closest to its limit."
                )
                FeatureLine(
                    systemImage: "bell.badge",
                    text: "Get a heads-up before you run out, and when a window resets."
                )
            }
            buttons
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 480)
        .onDisappear {
            if opensAddEditorOnClose {
                router.presentAdd()
            }
        }
    }

    private var header: some View {
        VStack(spacing: Theme.Spacing.s) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 72, height: 72)
                    .accessibilityHidden(true)
            }
            Text("Welcome to Cupo")
                .font(.title2.weight(.semibold))
            Text("Your AI agents’ limits, always in view.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var discovery: some View {
        if found.isEmpty {
            Text("No agents were found on this Mac. You can add one by hand.")
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Cupo found these agents on this Mac. Choose the ones to track:")
                    .fixedSize(horizontal: false, vertical: true)
                AgentDiscoveryList(agents: found, unticked: $unticked)
            }
        }
    }

    private var buttons: some View {
        let chosen = AgentDiscoveryRules.chosen(found, unticked: unticked)
        return HStack {
            Button("Add an Agent…") {
                finish(addingAgent: true)
            }
            .buttonStyle(.bordered)
            Spacer()
            Button(AgentDiscoveryRules.welcomeDefaultTitle(chosenCount: chosen.count)) {
                finish(addingAgent: false)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
    }

    /// Records the answer (the ticked agents are tracked, and onboarding is complete), asks for notification permission and
    /// closes the sheet. "Add an Agent…" also opens the editor once the sheet has gone.
    private func finish(addingAgent: Bool) {
        model.addDiscoveredAgents(AgentDiscoveryRules.chosen(found, unticked: unticked))
        model.completeOnboarding()
        if !model.isDemo {
            Task {
                _ = await NotificationService.shared.requestAuthorization()
            }
        }
        opensAddEditorOnClose = addingAgent
        router.isWelcomePresented = false
    }
}

/// One of the three lines that explain what Cupo does: a symbol and a sentence.
private struct FeatureLine: View {
    let systemImage: String
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
