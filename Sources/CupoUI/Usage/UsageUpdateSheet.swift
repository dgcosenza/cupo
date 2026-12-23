import SwiftUI
import CupoCore

/// The compact sheet that enters the current figures of a hand-maintained agent: for each window, the share used and the
/// next reset, without the rest of the editor. Save writes only the windows that changed, and Cancel leaves the agent as it was.
struct UsageUpdateSheet: View {
    /// The agent whose usage is entered.
    let accountID: UUID
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        if let account = model.account(id: accountID) {
            UsageUpdateForm(account: account, now: model.now)
        } else {
            missingAgent
        }
    }

    /// The notice for an agent deleted while the sheet was open. Its only action closes the sheet.
    private var missingAgent: some View {
        ContentUnavailableView {
            Label("Agent Not Found", systemImage: "questionmark.circle")
        } description: {
            Text("This agent was deleted, so its usage cannot be updated.")
        } actions: {
            Button("Close") {
                router.usageUpdate = nil
            }
            .keyboardShortcut(.cancelAction)
            .buttonStyle(.borderedProminent)
        }
        .frame(width: UsageUpdateLayout.width, height: 280)
    }
}

/// The size of the Update Usage sheet, in points.
enum UsageUpdateLayout {
    /// The width of the sheet, which is compact on purpose: it holds a few windows and nothing else.
    static let width: CGFloat = 420
}

/// The form of one agent. It edits rows that start from the figures the Overview shows at the moment the sheet opens.
private struct UsageUpdateForm: View {
    let account: AgentAccount
    let seededWindows: [ManualWindow]
    @State private var rows: [UsageUpdateRow]
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL

    init(account: AgentAccount, now: Date) {
        self.account = account
        let editable = UsageUpdateRules.editableWindows(for: account, now: now)
        self.seededWindows = account.manualWindows.isEmpty ? editable : []
        _rows = State(initialValue: UsageUpdateRules.rows(for: editable, now: now))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                Form {
                    ForEach($rows) { $row in
                        UsageWindowSection(row: $row, locale: model.settings.displayLocale)
                    }
                }
                .formStyle(.grouped)
            }
            .frame(maxHeight: 480)
            Divider()
            bottomBar
        }
        .frame(width: UsageUpdateLayout.width)
    }

    /// The agent’s icon and name, and the page that shows its limits when the agent names one.
    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.s) {
            ProviderIconView(account: account, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Update Usage")
                    .font(.title3.weight(.semibold))
                Text(verbatim: account.name)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Theme.Spacing.s)
            if let page = AgentIdentity.make(for: account).usagePageURL {
                ActivatingButton {
                    openURL(page)
                } label: { presses in
                    Label {
                        Text("Open Usage Limits")
                    } icon: {
                        Image(systemName: "arrow.up.right.square")
                            .cupoSymbolEffect(.openLink, trigger: presses)
                    }
                }
                .buttonStyle(.bordered)
                .help("Open the page that shows this agent’s current limits")
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
    }

    /// Cancel closes without a change; Save writes the changed windows and closes.
    private var bottomBar: some View {
        HStack(spacing: Theme.Spacing.s) {
            Spacer(minLength: Theme.Spacing.s)
            Button("Cancel") {
                router.usageUpdate = nil
            }
            .keyboardShortcut(.cancelAction)
            Button("Save") {
                save()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityIdentifier(AccessibilityID.usageSave)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
    }

    /// Writes the rows into the agent as the model holds it now, and closes the sheet. The model is asked only when a
    /// window changed, so Save with nothing changed writes nothing.
    private func save() {
        guard let current = model.account(id: account.id) else {
            router.usageUpdate = nil
            return
        }
        let updated = UsageUpdateRules.apply(rows, to: current, now: model.now, seededWindows: seededWindows)
        if updated != current {
            model.updateAccount(updated)
        }
        router.usageUpdate = nil
    }
}

/// One window of the sheet: its title, the share used with a slider, and the next reset with a date and time picker.
private struct UsageWindowSection: View {
    @Binding var row: UsageUpdateRow
    let locale: Locale
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        Section {
            LabeledContent("Used") {
                HStack(spacing: Theme.Spacing.xs) {
                    // Continuous, as in the editor: the value is rounded to a whole percent when it is written.
                    Slider(value: usedPercentBinding, in: 0...100)
                        .accessibilityLabel("Used")
                        .accessibilityIdentifier(AccessibilityID.usageUsed(row.id))
                    Text(usedText)
                        .monospacedDigit()
                        .contentTransition(motion.allowsMovement ? .numericText() : .identity)
                        .frame(width: 44, alignment: .trailing)
                }
            }
            LabeledContent(resetTitle) {
                DatePicker(
                    resetTitle,
                    selection: $row.resetsAt,
                    in: row.resetRange,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .environment(\.locale, locale)
            }
        } header: {
            Text(verbatim: row.title)
        } footer: {
            if row.isScheduleSuggested {
                Text("Cupo suggests this date. Check it: saving the usage or a new date confirms it.")
            }
        }
    }

    /// The reset field’s label. A suggested reset is labelled so that it is not taken for a reset the person has set.
    private var resetTitle: LocalizedStringKey {
        row.isScheduleSuggested ? "Resets — check this date" : "Resets"
    }

    /// The slider’s value: zero while no figure has been chosen, and moving the slider chooses one.
    private var usedPercentBinding: Binding<Double> {
        Binding(
            get: { row.usedPercent ?? 0 },
            set: { row.usedPercent = $0 }
        )
    }

    /// The share as text, or an em dash while the window has never been entered and no figure has been chosen.
    private var usedText: String {
        guard let percent = row.usedPercent else { return "—" }
        return PercentFormatter.percent(percent / 100)
    }
}
