import SwiftUI
import CupoCore

/// The sheet that adds an agent or edits one. It works on a draft copy, so the model changes only when the user confirms;
/// leaving with unsaved changes asks first.
public struct AgentEditorSheet: View {
    private let mode: EditorMode
    @Environment(AppModel.self) private var model

    /// - Parameter mode: whether the sheet adds an agent or edits an existing one.
    public init(mode: EditorMode) {
        self.mode = mode
    }

    public var body: some View {
        EditorSession(mode: mode, existing: existingAccount)
    }

    /// The agent being edited, as the model holds it now; `nil` when adding or when the agent no longer exists.
    private var existingAccount: AgentAccount? {
        guard case .edit(let id) = mode else { return nil }
        return model.account(id: id)
    }
}

/// The size of the editor sheet, in points.
enum EditorLayout {
    /// The width of the sheet.
    static let width: CGFloat = 560
    /// The tallest the sheet grows before its form scrolls; the header and the bottom bar stay in place.
    static let maxHeight: CGFloat = 640
}

/// One presentation of the editor: the screen it shows, the draft being changed and the original that it is compared with.
private struct EditorSession: View {
    let mode: EditorMode
    @State private var stage: EditorStage
    @State private var draft: AgentAccount
    @State private var original: AgentAccount
    /// The leave that waits for the answer to "Discard Changes?".
    @State private var pendingExit: EditorExit?
    /// Set when the user asks to delete the agent. The deletion is requested once the sheet has gone.
    @State private var isDeletePending = false
    /// Set by "Scan This Mac". The scan sheet opens once this sheet has gone, because SwiftUI cannot present two sheets at once.
    @State private var opensScanOnClose = false
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.cupoMotion) private var motion

    init(mode: EditorMode, existing: AgentAccount?) {
        self.mode = mode
        // A new agent’s draft is made when the user picks a provider. Until then this placeholder is never shown.
        let starting = existing ?? AgentAccount(name: "", provider: .manual)
        _stage = State(initialValue: EditorStage.initial(for: mode, accountExists: existing != nil))
        _draft = State(initialValue: starting)
        _original = State(initialValue: starting)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            // Choosing an agent pushes its form in from the trailing edge; without movement it simply fades in.
            screen
                .transition(motion.allowsMovement ? .push(from: .trailing) : .opacity)
            if stage != .missing {
                Divider()
                bottomBar
            }
        }
        .animation(motion.animation(Motion.state), value: stage)
        .frame(width: EditorLayout.width)
        .frame(maxHeight: EditorLayout.maxHeight)
        .confirmationDialog(
            "Discard Changes?",
            isPresented: isDiscardPresented,
            titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) {
                discardPendingExit()
            }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Your changes will not be saved.")
        }
        .onDisappear {
            requestDeletionIfPending()
            if opensScanOnClose {
                router.presentScan()
            }
        }
    }

    // MARK: Layout

    /// The screen that the stage shows.
    @ViewBuilder
    private var screen: some View {
        switch stage {
        case .gallery:
            ProviderGallery(onChoose: choose)
        case .form:
            EditorFormView(draft: $draft)
        case .missing:
            missingAgent
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.s) {
            if stage == .form {
                ProviderIconView(account: draft, size: 32)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(headerTitle)
                    .font(.title3.weight(.semibold))
                headerSubtitle
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
    }

    @ViewBuilder
    private var headerSubtitle: some View {
        switch stage {
        case .gallery:
            Text("Choose an agent to track.")
                .font(.callout)
                .foregroundStyle(.secondary)
        case .form:
            Text(LocalizedStringKey(AgentIdentity.make(for: draft).displayName))
                .font(.callout)
                .foregroundStyle(.secondary)
        case .missing:
            EmptyView()
        }
    }

    private var bottomBar: some View {
        HStack(spacing: Theme.Spacing.s) {
            leadingAction
            Spacer(minLength: Theme.Spacing.s)
            Button("Cancel") {
                leave(.close)
            }
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier(AccessibilityID.editorCancel)
            if stage == .form {
                Button(confirmTitle) {
                    confirm()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!EditorDraftRules.canConfirm(draft))
                .accessibilityIdentifier(AccessibilityID.editorConfirm)
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
    }

    /// Back on a new agent’s form; Delete on an existing agent’s form. Nothing on the gallery.
    @ViewBuilder
    private var leadingAction: some View {
        if stage == .gallery {
            Button("Scan This Mac") {
                scanThisMac()
            }
            .help("Look for agents on this Mac and ask before adding any")
        } else if stage == .form {
            if isAdding {
                Button {
                    leave(.gallery)
                } label: {
                    Label("Back", systemImage: "chevron.backward")
                }
                .keyboardShortcut("[", modifiers: .command)
                .help("Choose another agent (⌘[)")
            } else {
                Button("Delete Agent…", role: .destructive) {
                    deleteAgent()
                }
                .accessibilityIdentifier(AccessibilityID.editorDelete)
            }
        }
    }

    private var missingAgent: some View {
        ContentUnavailableView {
            Label("Agent Not Found", systemImage: "questionmark.circle")
        } description: {
            Text("This agent was deleted, so it cannot be edited.")
        } actions: {
            Button("Close") {
                router.editor = nil
            }
            .keyboardShortcut(.cancelAction)
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 280)
    }

    // MARK: Derived values

    private var isAdding: Bool {
        mode == .add
    }

    /// The agent as the model holds it now, when an existing agent is edited; `nil` when adding or when it is gone.
    private var currentAgent: AgentAccount? {
        guard case .edit(let id) = mode else { return nil }
        return model.account(id: id)
    }

    private var headerTitle: LocalizedStringKey {
        isAdding ? "Add Agent" : "Edit Agent"
    }

    private var confirmTitle: LocalizedStringKey {
        isAdding ? "Add Agent" : "Save"
    }

    /// Whether leaving now would throw away edits. The gallery holds no draft, so it never does.
    private var hasChanges: Bool {
        stage == .form && EditorDraftRules.hasChanges(draft, comparedTo: original)
    }

    private var isDiscardPresented: Binding<Bool> {
        Binding(
            get: { pendingExit != nil },
            set: { presented in
                if !presented {
                    pendingExit = nil
                }
            }
        )
    }

    // MARK: Actions

    /// Makes the draft of the chosen tile and shows its form: a built-in agent from the engine, or a tool from the template
    /// catalog, with its name, symbol, tint, windows and plan note filled in.
    private func choose(_ choice: GalleryChoice) {
        let fresh: AgentAccount
        switch choice {
        case .provider(let kind):
            fresh = model.makeDraftAccount(kind: kind)
        case .template(let template):
            fresh = AgentTemplateDraft.make(template, existing: model.accounts, now: model.now)
        }
        draft = fresh
        original = fresh
        stage = .form
    }

    private func leave(_ exit: EditorExit) {
        switch EditorExitStep.make(leaving: exit, hasChanges: hasChanges) {
        case .perform(let step):
            perform(step)
        case .confirmDiscard(let step):
            pendingExit = step
        }
    }

    private func discardPendingExit() {
        guard let exit = pendingExit else { return }
        pendingExit = nil
        perform(exit)
    }

    private func perform(_ exit: EditorExit) {
        switch exit {
        case .close:
            router.editor = nil
        case .gallery:
            stage = .gallery
        }
    }

    /// Hands the draft to the model, then closes the sheet. An edit writes only what the sheet changed, over the agent
    /// as the model holds it now.
    private func confirm() {
        let toSave: AgentAccount
        if let current = currentAgent {
            toSave = EditorDraftRules.merged(draft: draft, original: original, current: current)
        } else {
            toSave = draft
        }
        guard let commit = EditorCommit.make(for: mode, draft: toSave) else { return }
        switch commit {
        case .add(let account):
            model.addAccount(account)
        case .update(let account):
            model.updateAccount(account)
        }
        router.editor = nil
    }

    /// Closes the gallery; the scan sheet opens once this sheet has gone, so that the person sees one sheet at a time.
    private func scanThisMac() {
        opensScanOnClose = true
        router.editor = nil
    }

    /// Closes the sheet first; the deletion is requested when the sheet has gone.
    private func deleteAgent() {
        isDeletePending = true
        router.editor = nil
    }

    /// Asks for the deletion once the sheet has gone, so that the one confirmation RootView owns is the one the user sees.
    private func requestDeletionIfPending() {
        guard isDeletePending, case .edit(let id) = mode else { return }
        isDeletePending = false
        router.requestDelete([id])
    }
}
