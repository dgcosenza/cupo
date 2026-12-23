import SwiftUI
import CupoCore

/// The main window: the sidebar beside the detail area, with the editor sheet, the delete confirmation and the welcome
/// sheet. The window’s minimum size is 780 by 520 points.
public struct RootView: View {
    private let windowSize: CGSize?
    /// `true` when the app runs with `--background`: the window is kept behind the windows of other applications.
    private let isBackground: Bool
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    /// The agents of the latest deletion request. The router clears its request as the dialog closes, and the dialog’s
    /// title must not change while it animates away.
    @State private var shownDeletionAccounts: [AgentAccount] = []

    /// - Parameters:
    ///   - windowSize: the content size requested by `--window-size`, or `nil` for the default.
    ///   - isBackground: `true` for `--background`, which keeps the window behind other applications.
    public init(windowSize: CGSize? = nil, isBackground: Bool = false) {
        self.windowSize = windowSize
        self.isBackground = isBackground
    }

    public var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            MainDetailView()
        }
        .frame(minWidth: 780, minHeight: 520)
        .background(WindowSizeSetter(size: windowSize))
        .background(BackgroundWindowPlacer(isBackground: isBackground))
        .focusedSceneValue(\.agentFocus, currentFocus)
        .focusedSceneValue(\.sheetPresented, router.isSheetPresented || newAgentsPresented.wrappedValue)
        .sheet(item: Bindable(router).editor) { mode in
            AgentEditorSheet(mode: mode)
        }
        .sheet(item: Bindable(router).usageUpdate) { request in
            UsageUpdateSheet(accountID: request.accountID)
        }
        .sheet(isPresented: Bindable(router).isWelcomePresented) {
            // The first-launch question is read once here, when the sheet opens: the model empties it on the answer.
            WelcomeSheet(found: model.pendingDiscoveryScope == .firstLaunch ? model.pendingDiscovery : [])
        }
        .sheet(isPresented: newAgentsPresented) {
            NewAgentsSheet(offered: model.pendingDiscovery)
        }
        .sheet(isPresented: Bindable(router).isScanPresented) {
            AgentScanSheet()
        }
        .confirmationDialog(
            Text(verbatim: DeletionPrompt.title(for: dialogAccounts)),
            isPresented: isDeletionPresented,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                confirmDeletion()
            }
            .accessibilityIdentifier(AccessibilityID.confirmDelete)
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier(AccessibilityID.cancelDelete)
        } message: {
            Text("Its usage history will be removed. Your sign-in for the agent itself is not affected.")
        }
        .onChange(of: router.deletionRequest) { _, request in
            if request != nil {
                shownDeletionAccounts = pendingDeletion
            }
        }
        // Any change of the storage notice ends the dismissal of the one before it, so a message that returns later is
        // shown again. The window stays on screen whichever page is open, so no change is missed.
        .onChange(of: model.lastStorageError) { _, _ in
            router.dismissedStorageMessage = nil
        }
    }

    /// The agent the window shows, for the menu bar’s agent commands; `nil` on the Overview.
    private var currentFocus: AgentFocus? {
        guard case .agent(let id) = router.selection, let account = model.account(id: id) else { return nil }
        let descriptor = ProviderCatalog.descriptor(for: account.provider)
        return AgentFocus(
            id: id,
            isEnabled: account.isEnabled,
            isManuallyTracked: UsageUpdateRules.offers(to: descriptor, snapshot: model.snapshot(for: id))
        )
    }

    /// The agents awaiting confirmation, in sidebar order.
    private var pendingDeletion: [AgentAccount] {
        guard let ids = router.deletionRequest else { return [] }
        return model.accounts.filter { ids.contains($0.id) }
    }

    /// The agents the dialog names: the pending request, or the last one while the dialog is closing.
    private var dialogAccounts: [AgentAccount] {
        router.deletionRequest == nil ? shownDeletionAccounts : pendingDeletion
    }

    /// The New Agents sheet is shown while the model holds a question about new agents, and never together with the welcome
    /// sheet. Closing it declines the question, as "Not Now" does, so that the same agents are not offered again.
    private var newAgentsPresented: Binding<Bool> {
        Binding(
            get: {
                model.pendingDiscoveryScope == .newSinceLastOffer && !model.pendingDiscovery.isEmpty && !router.isWelcomePresented
            },
            set: { presented in
                if !presented {
                    model.dismissPendingDiscovery()
                }
            }
        )
    }

    /// Presented while a deletion is pending. Dismissing the dialog cancels the request.
    private var isDeletionPresented: Binding<Bool> {
        Binding(
            get: { router.deletionRequest != nil },
            set: { presented in
                if !presented {
                    router.deletionRequest = nil
                }
            }
        )
    }

    private func confirmDeletion() {
        guard let ids = router.deletionRequest else { return }
        AgentActions(model: model, router: router).confirmDelete(ids)
    }
}
