import SwiftUI
import CupoCore

/// The agent the key window shows. The menu bar’s agent commands read it, so they act on that agent and are disabled
/// when the Overview is showing.
public struct AgentFocus: Equatable, Sendable {
    public let id: UUID
    public let isEnabled: Bool
    /// `true` when the agent is tracked by hand, so that its usage can be entered from the Agent menu.
    public let isManuallyTracked: Bool

    /// - Parameters:
    ///   - id: the agent in focus.
    ///   - isEnabled: whether the agent is tracked; a paused agent cannot be refreshed.
    ///   - isManuallyTracked: whether the agent is hand-maintained, so Update Usage applies to it.
    public init(id: UUID, isEnabled: Bool, isManuallyTracked: Bool = false) {
        self.id = id
        self.isEnabled = isEnabled
        self.isManuallyTracked = isManuallyTracked
    }
}

private struct AgentFocusKey: FocusedValueKey {
    typealias Value = AgentFocus
}

private struct SheetPresentedKey: FocusedValueKey {
    typealias Value = Bool
}

public extension FocusedValues {
    /// The agent shown by the focused window, or `nil` on the Overview.
    var agentFocus: AgentFocus? {
        get { self[AgentFocusKey.self] }
        set { self[AgentFocusKey.self] = newValue }
    }

    /// `true` while the focused window has the editor or the welcome sheet open.
    var sheetPresented: Bool? {
        get { self[SheetPresentedKey.self] }
        set { self[SheetPresentedKey.self] = newValue }
    }
}

/// The menu bar commands: Add Agent replaces New, the View menu gains Overview, and an Agent menu holds the agent actions.
public struct CupoCommands: Commands {
    private let model: AppModel
    private let router: AppRouter
    private let aiRewire: AIRewireAction?
    @FocusedValue(\.agentFocus) private var focus: AgentFocus?
    @FocusedValue(\.sheetPresented) private var sheetPresented: Bool?
    /// Opens the main window when a command changes something that is shown there. The app keeps running after its last
    /// window closes, so a menu command must bring the window back rather than change a hidden state.
    @Environment(\.openWindow) private var openWindow

    /// Whether `command` may run now, given the focused agent and whether a sheet is open.
    private func isEnabled(_ command: AgentCommand) -> Bool {
        CommandAvailability.isEnabled(command, focus: focus, isSheetPresented: sheetPresented ?? false)
    }

    /// The agents the sidebar shows: the ones that match its search, so Next Agent never selects a hidden agent.
    private var visibleAgents: [AgentAccount] {
        AgentSearch.filter(model.accounts, query: router.agentSearchText)
    }

    /// - Parameters:
    ///   - model: the app’s model, which the commands act on.
    ///   - router: the main window’s navigation, which the commands move.
    ///   - aiRewire: optional AI-Rewire controller for the Run AI-Rewire command.
    public init(model: AppModel, router: AppRouter, aiRewire: AIRewireAction? = nil) {
        self.model = model
        self.router = router
        self.aiRewire = aiRewire
    }

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Agent…") {
                router.presentAdd()
                openWindow(id: "main")
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(!isEnabled(.addAgent))
            // Scan for Agents… has the availability of Add Agent: it is off while a sheet is open.
            Button("Scan for Agents…") {
                router.presentScan()
                openWindow(id: "main")
            }
            .disabled(!isEnabled(.addAgent))
        }
        CommandGroup(before: .sidebar) {
            Button("Overview") {
                router.selection = .overview
                openWindow(id: "main")
            }
            .keyboardShortcut("1", modifiers: .command)

            Divider()

            Button("Next Agent") {
                router.selectAdjacentAgent(in: visibleAgents, step: 1)
                openWindow(id: "main")
            }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(visibleAgents.isEmpty || (sheetPresented ?? false))

            Button("Previous Agent") {
                router.selectAdjacentAgent(in: visibleAgents, step: -1)
                openWindow(id: "main")
            }
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(visibleAgents.isEmpty || (sheetPresented ?? false))

            Button("Clear Search") {
                router.agentSearchText = ""
            }
            .disabled(router.agentSearchText.isEmpty)

            Divider()

            Button("Sort Agents by Name") {
                model.sortAccountsByName()
            }
            .disabled(model.accounts.count < 2 || (sheetPresented ?? false))
        }
        CommandMenu("Agent") {
            Button("Refresh All") {
                AgentActions(model: model, router: router).refreshAll()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!AgentActions(model: model, router: router).canRefreshAll)

            Button("Refresh Selected") {
                if let focus {
                    AgentActions(model: model, router: router).refresh(focus.id)
                }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!isEnabled(.refreshSelected))

            if let aiRewire {
                Button(aiRewire.isRunning ? "AI-Rewire is Running…" : "Run AI-Rewire") {
                    aiRewire.start()
                }
                .disabled(model.isDemo || aiRewire.isRunning || !aiRewire.isAvailable)
            }

            Divider()

            Button("Edit…") {
                if let focus {
                    router.presentEdit(focus.id)
                }
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(!isEnabled(.edit))

            Button("Update Usage…") {
                if let focus {
                    router.presentUsageUpdate(focus.id)
                }
            }
            .keyboardShortcut("u", modifiers: .command)
            .disabled(!CommandAvailability.isUpdateUsageEnabled(focus: focus, isSheetPresented: sheetPresented ?? false))

            Button("Duplicate") {
                if let focus {
                    AgentActions(model: model, router: router).duplicate(focus.id)
                }
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(!isEnabled(.duplicate))

            Button(toggleTitle) {
                if let focus {
                    AgentActions(model: model, router: router).toggleEnabled(focus.id)
                }
            }
            .disabled(!isEnabled(.toggleEnabled))

            Button("Copy Diagnostics") {
                if let focus {
                    AgentActions(model: model, router: router).copyDiagnostics(focus.id)
                }
            }
            .disabled(focus == nil)

            Divider()

            Button("Delete…") {
                if let focus {
                    router.requestDelete([focus.id])
                }
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(!isEnabled(.delete))
        }
    }

    /// "Enable" for a paused agent, otherwise "Disable".
    private var toggleTitle: LocalizedStringKey {
        focus?.isEnabled == false ? "Enable" : "Disable"
    }
}
