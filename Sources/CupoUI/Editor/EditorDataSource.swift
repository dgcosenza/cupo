import SwiftUI
import CupoCore

/// The data source of a built-in agent: where its numbers come from, one field per setting, and a Test Connection check.
struct DataSourceSection: View {
    @Binding var draft: AgentAccount
    @Environment(AppModel.self) private var model
    @State private var connection: ConnectionCheck = .idle
    @State private var connectionTask: Task<Void, Never>?
    /// When the finished test was made, so its result can say how old it is.
    @State private var checkedAt: Date?

    var body: some View {
        let descriptor = ProviderCatalog.descriptor(for: draft.provider)
        Section {
            ForEach(descriptor.settingsFields) { field in
                DataSourceFieldRow(field: field, text: settingBinding(for: field.key))
            }
            HStack(spacing: Theme.Spacing.s) {
                Button("Test Connection") {
                    runConnectionTest()
                }
                .disabled(connection.isTesting)
                .help("Read this agent’s usage once to check the sign-in and the settings above")
                // The spinner gives way to a tick or a cross by a replacing transition, and the result plays its motion once.
                ConnectionIndicator(check: connection)
            }
            ConnectionResultRows(check: connection, checkedAt: checkedAt)
        } header: {
            Text("Data Source")
        } footer: {
            WindowsAndSourceNotes(descriptor: descriptor)
        }
        // A changed setting makes an earlier result out of date, so the result goes with it.
        .onChange(of: draft.settings) { _, _ in
            cancelConnectionTest()
        }
    }

    /// A binding to one setting. An empty field removes the key, so the agent falls back to the default.
    private func settingBinding(for key: String) -> Binding<String> {
        Binding(
            get: { draft.settings[key] ?? "" },
            set: { text in
                var edited = draft
                edited.settings[key] = DataSourceDraft.storedValue(text)
                draft = edited
            }
        )
    }

    private func runConnectionTest() {
        connectionTask?.cancel()
        connection = .testing
        checkedAt = nil
        let account = draft
        let descriptor = ProviderCatalog.descriptor(for: account.provider)
        connectionTask = Task { @MainActor in
            let result = await model.testConnection(for: account)
            guard !Task.isCancelled else { return }
            connection = .finished(ConnectionOutcome.make(result, descriptor: descriptor))
            checkedAt = model.now
        }
    }

    private func cancelConnectionTest() {
        connectionTask?.cancel()
        connectionTask = nil
        connection = .idle
        checkedAt = nil
    }
}

/// The data source of an agent tracked by hand: how its windows behave and where its figures come from, and the usage page
/// that shows them when the agent names one. Nothing is read for such an agent, so it has no settings and no connection test.
struct ManualDataSourceSection: View {
    let descriptor: ProviderDescriptor
    /// The page that shows the agent’s limits: the template’s for an agent made from one, otherwise the provider’s.
    let usagePageURL: URL?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            if let page = usagePageURL {
                ActivatingButton(action: { openURL(page) }) { presses in
                    Label {
                        Text("Open Usage Limits")
                    } icon: {
                        Image(systemName: "arrow.up.right.square")
                            .cupoSymbolEffect(.openLink, trigger: presses)
                    }
                }
                .help("Open the page that shows this agent’s current limits")
            }
        } header: {
            Text("Data Source")
        } footer: {
            WindowsAndSourceNotes(descriptor: descriptor)
        }
    }
}

/// The two notes every agent’s data source shows, in the footer of its section: how its windows work, then where its
/// numbers come from.
struct WindowsAndSourceNotes: View {
    let descriptor: ProviderDescriptor

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(LocalizedStringKey(descriptor.windowsNote))
            Text(LocalizedStringKey(descriptor.dataSourceNote))
        }
    }
}

/// One setting of the data source: its label, a field whose placeholder describes the default, and its help as a caption.
struct DataSourceFieldRow: View {
    let field: ProviderSettingField
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            LabeledContent {
                // The default is a prompt, not a title: a title would show up as a second label inside the row.
                TextField(text: $text, prompt: Text(LocalizedStringKey(field.placeholder))) {
                    EmptyView()
                }
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .accessibilityLabel(LocalizedStringKey(field.label))
            } label: {
                Text(LocalizedStringKey(field.label))
            }
            Text(LocalizedStringKey(field.help))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .help(LocalizedStringKey(field.help))
    }
}

/// The inline result of Test Connection: the windows found, a note that none were, or the failure with its hint.
struct ConnectionResultRows: View {
    let check: ConnectionCheck
    /// When the finished test was made. The windows keep counting down, and this line says when the check was made.
    let checkedAt: Date?
    @Environment(AppModel.self) private var model

    var body: some View {
        switch check {
        case .idle, .testing:
            EmptyView()
        case .finished(let outcome):
            outcomeRows(outcome)
            if let checkedAt {
                Text(verbatim: ConnectionCheckLabel.make(checkedAt: checkedAt, locale: model.settings.displayLocale))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func outcomeRows(_ outcome: ConnectionOutcome) -> some View {
        switch outcome {
        case .windows(let windows):
            ForEach(Array(windows.enumerated()), id: \.offset) { _, window in
                ConnectionWindowRow(window: window)
            }
        case .noWindows:
            Text("No usage windows were reported.")
                .foregroundStyle(.secondary)
        case .failed(let status, let hint):
            StatusBanner(
                status: status,
                hint: hint,
                onOpenFullDiskAccess: { SystemSettingsLink.openFullDiskAccess() }
            )
        }
    }
}

/// One window found by a connection test: a green check, its summary, and its reset time when it is known. The window is
/// drawn as it reads now, so the countdown in the summary keeps running for as long as the result is shown.
struct ConnectionWindowRow: View {
    let window: QuotaWindow
    @Environment(AppModel.self) private var model

    var body: some View {
        LiveWindowPresentation(
            window: window,
            mode: model.settings.displayMode,
            locale: model.settings.displayLocale,
            now: model.now
        ) { presentation in
            let line = ConnectionWindowLine.make(presentation)
            HStack(alignment: .top, spacing: Theme.Spacing.xs) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(verbatim: line.summary)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    if let absolute = line.absoluteReset {
                        Text(verbatim: absolute)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
