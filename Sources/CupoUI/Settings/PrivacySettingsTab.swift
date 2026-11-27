import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CupoCore

/// The Privacy & Data tab: what is hidden, what each agent reads, where the data lives, backup and the usage history.
struct PrivacySettingsTab: View {
    @Environment(AppModel.self) private var appModel
    @Environment(AIRewireAction.self) private var aiRewire
    @State private var isConfirmingClear = false
    /// The backup chosen in the open panel, waiting for the confirmation that replaces the current agents.
    @State private var pendingRestore: PendingRestore?
    /// The result of an export or a restore, shown in an alert.
    @State private var outcome: BackupOutcome?
    /// `true` while the usage history is being read for an export.
    @State private var isExportingHistory = false
    /// Which edges of the provider list have rows beyond them, so that only those edges fade.
    @State private var listEdges = MenuBarListEdges.none
    /// The height of the provider list: about four agents show at once, and the rest scroll into view.
    private static let providerListHeight: CGFloat = 360

    var body: some View {
        @Bindable var model = appModel
        Form {
            Section {
                Toggle("Hide account email addresses", isOn: $model.settings.hideAccountLabels)
            } footer: {
                Text("Hides the account label some agents report, such as the email address of the signed-in account.")
            }
            Section {
                Button("Export Backup…") {
                    exportBackup()
                }
                Button("Export Usage History…") {
                    Task { await exportHistory() }
                }
                .disabled(isExportingHistory)
                Button("Import Backup…") {
                    chooseBackup()
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("A backup holds your agents and settings, never a sign-in token. Restoring one replaces the agents and settings you have now.")
            }
            .disabled(appModel.isDemo || appModel.isDataFolderInUse)
            Section {
                Button("Show Data Folder in Finder") {
                    DataFolder.reveal(model.dataFolderURL)
                }
                .disabled(!DataFolder.isAvailable(isDemo: model.isDemo) || model.dataFolderURL == nil)
                Button("Clear Usage History…", role: .destructive) {
                    isConfirmingClear = true
                }
            }
            if aiRewire.isAvailable {
                Section {
                    Button {
                        aiRewire.start()
                    } label: {
                        if aiRewire.isRunning {
                            Label("AI-Rewire is running", systemImage: "arrow.triangle.2.circlepath")
                        } else {
                            Label("Run AI-Rewire Now", systemImage: "brain")
                        }
                    }
                    .disabled(appModel.isDemo || aiRewire.isRunning)
                    .accessibilityIdentifier(AccessibilityID.runAIRewire)
                    if aiRewire.isRunning {
                        ProgressView()
                            .controlSize(.small)
                    }
                    SettingsNote(text: appModel.isDemo
                        ? String(localized: "AI-Rewire is unavailable in demo mode.")
                        : aiRewire.statusText)
                } header: {
                    Text("AI-Rewire")
                } footer: {
                    Text("Reads local AI session history and refreshes ~/AI-Brain. Cupo starts it only when you click the button and does not display or save its output.")
                }
            }
            Section {
                // A scroll region of fixed height. The descriptions are long, and the window that hosts these settings is
                // sized from the height of the tab, so an unbounded list would make the window taller than most screens.
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        ForEach(ProviderCatalog.all.indices, id: \.self) { index in
                            if index > 0 {
                                Divider()
                            }
                            ProviderPrivacyRow(descriptor: ProviderCatalog.all[index])
                        }
                    }
                    .padding(.vertical, Theme.Spacing.xxs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onScrollGeometryChange(for: MenuBarListEdges.self) { geometry in
                    MenuBarListEdges.make(
                        offset: geometry.contentOffset.y,
                        visibleHeight: geometry.containerSize.height,
                        contentHeight: geometry.contentSize.height
                    )
                } action: { _, edges in
                    listEdges = edges
                }
                // A row cut by the bottom of the region would look broken, so the edge with rows beyond it fades.
                .listEdgeFade(listEdges)
                .frame(height: Self.providerListHeight)
            } header: {
                Text("What each agent reads")
            } footer: {
                Text(LocalizedStringKey(PrivacyParagraph.sandbox))
            }
        }
        .formStyle(.grouped)
        // The provider list makes this tab taller than a laptop screen. The form scrolls inside this height instead of
        // letting the Settings window grow past the bottom of the display.
        .frame(height: 620)
        .confirmationDialog(
            "Clear all usage history?",
            isPresented: $isConfirmingClear,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) {
                appModel.clearHistory()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Cupo removes the saved usage history of every agent. Agents, sign-ins and current usage are not affected.")
        }
        .confirmationDialog(
            restoreTitle,
            isPresented: restoreConfirmation,
            titleVisibility: .visible
        ) {
            Button("Replace Agents and Settings", role: .destructive) {
                restorePending()
            }
            Button("Cancel", role: .cancel) {
                pendingRestore = nil
            }
        } message: {
            Text("The agents and settings in the backup replace the ones you have now. Current usage readings are cleared. This cannot be undone.")
        }
        .alert(outcome?.title ?? "", isPresented: outcomeBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(outcome?.message ?? "")
        }
    }

    /// The confirmation is shown while a backup waits to be restored.
    private var restoreConfirmation: Binding<Bool> {
        Binding(
            get: { pendingRestore != nil },
            set: { if !$0 { pendingRestore = nil } }
        )
    }

    /// "Restore one agent?" or "Restore 3 agents?", named for the file just read.
    private var restoreTitle: String {
        guard let pendingRestore else { return String(localized: "Restore backup?") }
        return pendingRestore.accountCount == 1
            ? String(localized: "Restore one agent?")
            : String(localized: "Restore \(pendingRestore.accountCount) agents?")
    }

    /// The alert is shown while an export or restore has a result to report.
    private var outcomeBinding: Binding<Bool> {
        Binding(
            get: { outcome != nil },
            set: { if !$0 { outcome = nil } }
        )
    }

    // MARK: Backup actions

    /// Writes the current agents and settings to the JSON file the user chooses.
    private func exportBackup() {
        let data: Data
        do {
            data = try appModel.makeBackup()
        } catch {
            outcome = BackupOutcome(title: "Cupo could not make a backup", message: error.localizedDescription)
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export Cupo Backup"
        panel.nameFieldStringValue = BackupDocument.suggestedFilename(at: appModel.now)
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            outcome = BackupOutcome(title: "Backup exported",
                                    message: "Your agents and settings were saved in \(url.lastPathComponent).")
        } catch {
            outcome = BackupOutcome(title: "Cupo could not save the backup", message: error.localizedDescription)
        }
    }

    /// Writes every stored usage sample as a CSV file the user chooses.
    private func exportHistory() async {
        guard !isExportingHistory else { return }
        isExportingHistory = true
        defer { isExportingHistory = false }
        let csv: String
        do {
            csv = try await appModel.usageHistoryCSV()
        } catch {
            outcome = BackupOutcome(title: "Cupo could not read the usage history", message: error.localizedDescription)
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export Usage History"
        panel.nameFieldStringValue = UsageHistoryFilename.make(at: appModel.now)
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(csv.utf8).write(to: url, options: .atomic)
            outcome = BackupOutcome(title: "Usage history exported",
                                    message: "The samples were saved in \(url.lastPathComponent).")
        } catch {
            outcome = BackupOutcome(title: "Cupo could not save the usage history", message: error.localizedDescription)
        }
    }

    /// Reads the chosen backup and asks for the confirmation that replaces the current agents and settings.
    private func chooseBackup() {
        let panel = NSOpenPanel()
        panel.title = "Import Cupo Backup"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // Check the size before reading: a wrong choice in the open panel can be a file of any size. Mapping the file
            // also keeps a large selection from being copied into memory before the backup parser sees its header.
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
               size > BackupDocument.maximumBytes {
                throw BackupError.tooLarge
            }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let backup = try BackupDocument.decode(data)
            pendingRestore = PendingRestore(data: data, accountCount: backup.accounts.count)
        } catch {
            outcome = BackupOutcome(title: "Cupo could not read the backup", message: error.localizedDescription)
        }
    }

    /// Replaces the agents and settings with the chosen backup.
    private func restorePending() {
        guard let pending = pendingRestore else { return }
        pendingRestore = nil
        do {
            let count = try appModel.restoreBackup(pending.data)
            // The restored settings may change how every window looks or whether the app has a Dock icon.
            AppearanceService.apply(appModel.settings.appearance)
            DockIconService.apply(showDockIcon: appModel.settings.showDockIcon)
            outcome = BackupOutcome(title: "Backup restored",
                                    message: count == 1 ? "One agent was restored." : "\(count) agents were restored.")
        } catch {
            outcome = BackupOutcome(title: "Cupo could not restore the backup", message: error.localizedDescription)
        }
    }
}

/// The backup that the open panel chose, held until the user confirms the restore.
private struct PendingRestore {
    let data: Data
    let accountCount: Int
}

/// A sentence pair for the alert that reports an export or a restore.
private struct BackupOutcome {
    let title: String
    let message: String
}

/// The default name of the usage-history CSV, with the day it was exported.
enum UsageHistoryFilename {
    static func make(at date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return "Cupo Usage History \(day).csv"
    }
}

/// The Privacy & Data paragraph about the sandbox that confines each agent’s command-line tool. It names the folders that
/// `HelperConfinement` keeps those tools out of, so the text and the confinement agree.
enum PrivacyParagraph {
    static let sandbox = "Cupo runs each agent’s own command-line tool in a sandbox that cannot open or change your Desktop, Documents, Downloads, Movies, Music, Pictures or cloud-storage folders, so checking usage never touches your files."
}

/// One provider’s icon, name and a plain description of where its numbers come from.
private struct ProviderPrivacyRow: View {
    let descriptor: ProviderDescriptor

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            ProviderIconView(kind: descriptor.kind, size: 28)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(LocalizedStringKey(descriptor.displayName))
                    .font(.callout.weight(.semibold))
                Text(LocalizedStringKey(descriptor.dataSourceNote))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The data folder: where the saved agents, settings and history live, and whether it can be shown.
enum DataFolder {
    /// The folder is never revealed in demo mode, where nothing is saved there.
    static func isAvailable(isDemo: Bool) -> Bool {
        !isDemo
    }

    /// The item Finder selects for `folder`: the folder itself once it exists, otherwise its parent, so that a folder not
    /// yet created still shows where it will be. `nil` when the storage keeps no folder.
    static func target(for folder: URL?, exists: (URL) -> Bool) -> URL? {
        guard let folder else { return nil }
        return exists(folder) ? folder : folder.deletingLastPathComponent()
    }

    /// Selects the storage’s data folder in Finder, the folder the running copy actually reads and writes.
    @MainActor
    static func reveal(_ folder: URL?) {
        guard let target = target(for: folder, exists: { FileManager.default.fileExists(atPath: $0.path) }) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}
