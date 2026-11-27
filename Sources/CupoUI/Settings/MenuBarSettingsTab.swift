import SwiftUI
import CupoCore

/// The Menu Bar tab: what the menu bar item shows, the agent it follows when one is pinned, and a live preview of its label.
/// The tab changes a setting only when the user picks something: showing it never stores an agent on the user’s behalf.
struct MenuBarSettingsTab: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        @Bindable var model = appModel
        let offered = MenuBarChoice.offered(model.accounts)
        Form {
            Section {
                Picker("Show in the menu bar", selection: $model.settings.menuBarStyle) {
                    Text("Icon only").tag(MenuBarStyle.iconOnly)
                    Text("Most constrained window").tag(MenuBarStyle.mostConstrained)
                    Text("A specific agent").tag(MenuBarStyle.pinnedAccount)
                }
                if model.settings.menuBarStyle == .pinnedAccount {
                    Picker("Agent", selection: pinnedAccountBinding) {
                        Text("Choose an Agent").tag(nil as UUID?)
                        ForEach(offered) { account in
                            Text(verbatim: account.name).tag(account.id as UUID?)
                        }
                    }
                    .disabled(offered.isEmpty)
                    if MenuBarChoice.chosen(model.settings.menuBarAccountID, among: offeredIDs) == nil {
                        Text("The menu bar shows the most constrained window until you choose an agent.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                LabeledContent("Preview") {
                    MenuBarLabelView()
                }
            }
        }
        .formStyle(.grouped)
    }

    /// The agent the picker shows: the pinned one while it is enabled, otherwise nothing. Choosing an agent stores it.
    private var pinnedAccountBinding: Binding<UUID?> {
        Binding(
            get: { MenuBarChoice.chosen(appModel.settings.menuBarAccountID, among: offeredIDs) },
            set: { appModel.settings.menuBarAccountID = $0 }
        )
    }

    /// The enabled agents, which are the only ones the menu bar can follow.
    private var offeredIDs: [UUID] {
        MenuBarChoice.offered(appModel.accounts).map(\.id)
    }
}

/// Which agent a pinned menu bar item follows.
enum MenuBarChoice {
    /// The agents a pinned menu bar item can follow: the enabled ones, in list order. The menu bar shows nothing for a
    /// disabled agent, so it is not offered.
    static func offered(_ accounts: [AgentAccount]) -> [AgentAccount] {
        accounts.filter(\.isEnabled)
    }

    /// The pinned agent when it is among `accounts`, otherwise `nil`. A pin whose agent was deleted or paused is not
    /// replaced by another agent: the choice belongs to the user, so the picker shows that none is chosen.
    static func chosen(_ pinned: UUID?, among accounts: [UUID]) -> UUID? {
        guard let pinned, accounts.contains(pinned) else { return nil }
        return pinned
    }
}
