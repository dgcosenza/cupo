import SwiftUI
import CupoCore

/// One enabled agent in the popover: its icon, name and plan, then its windows or the one line that stands in for them.
/// The whole block is a button, and a click opens the agent in the main window.
struct MenuBarAccountBlock: View {
    let account: AgentAccount
    /// The moment the windows are read at; the popover advances it every 30 seconds.
    let now: Date
    /// Opens the agent in the main window.
    let onOpen: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let snapshot = model.snapshot(for: account.id)
        let windows = model.displayWindows(for: account.id, at: now)
        let content = MenuBarAccountContent.make(snapshot: snapshot, windows: windows)
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                header(plan: snapshot?.planName)
                MenuBarAccountContentView(content: content, facts: snapshot?.facts ?? [])
            }
            .padding(Theme.Spacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        // A row is a rounded highlight under the pointer and sinks when pressed.
        .buttonStyle(CupoRowButtonStyle())
        .accessibilityHint(String(localized: "Opens this agent in the Cupo window"))
        .accessibilityIdentifier(AccessibilityID.menuBarAgent(account.id))
    }

    /// The icon, the name and the plan badge on one line.
    private func header(plan: String?) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            ProviderIconView(account: account, size: 22, popTrigger: model.snapshot(for: account.id)?.lastSuccessAt)
            // The name is typed by the user, so it is shown as it is and never looked up as a localization key.
            Text(account.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Theme.Spacing.xs)
            if let plan {
                PlanBadge(plan)
            }
        }
    }
}

/// The part of an account’s block beneath its name, drawn from the decided content. `facts` are the account’s facts, which
/// name the agents of a window group.
struct MenuBarAccountContentView: View {
    let content: MenuBarAccountContent
    let facts: [UsageFact]

    var body: some View {
        switch content {
        case .loading:
            HStack(spacing: Theme.Spacing.xs) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .message(let line):
            MenuBarStatusLineView(line: line)
        case .windows(let groups, let staleNote):
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if let staleNote {
                    MenuBarStatusLineView(line: staleNote)
                }
                // Windows kept from an earlier success sit at 60% beneath the note, as the agent cards draw them.
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    ForEach(groups) { group in
                        MenuBarWindowGroupView(group: group, facts: facts)
                    }
                }
                .opacity(staleNote == nil ? 1 : 0.6)
            }
        }
    }
}

/// A group of windows: its name as a small heading when it has one, then one row per window. The popover leaves the
/// token figures out, as it is too narrow for them.
private struct MenuBarWindowGroupView: View {
    let group: WindowRanking.WindowGroup
    let facts: [UsageFact]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if let name = group.name {
                WindowGroupHeading(
                    name: name,
                    facts: facts,
                    titleFont: .caption2,
                    membersFont: .caption2,
                    usesSecondaryTitle: true
                )
            }
            ForEach(group.windows) { window in
                WindowRowView(window: window, showsTokenSummary: false)
            }
        }
    }
}

/// One line of status. The symbol is orange only when the user has to act.
struct MenuBarStatusLineView: View {
    let line: MenuBarStatusLine

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
            if let symbol = line.symbol {
                Image(systemName: symbol)
                    // Caption size, so the symbol sits at the height of the sentence beside it rather than towering over it.
                    .font(.caption)
                    .foregroundStyle(line.needsAttention ? Color.orange : Color.secondary)
                    // The sentence beside the symbol already says what happened, so the symbol is not read out.
                    .accessibilityHidden(true)
            }
            Text(LocalizedStringKey(line.text))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
