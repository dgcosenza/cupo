import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Editor draft rules")
struct EditorDraftRulesTests {
    private func weeklyWindow(title: String = "Weekly", used: Double = 10) -> ManualWindow {
        ManualWindow(
            title: title,
            kind: .weekly,
            periodSeconds: 604_800,
            anchor: editorTestNow.addingTimeInterval(604_800),
            usedPercent: used,
            usedUpdatedAt: editorTestNow
        )
    }

    @Test("A draft needs a name that is not blank")
    func nameRequired() {
        #expect(!EditorDraftRules.canConfirm(AgentAccount(name: "", provider: .codex)))
        #expect(!EditorDraftRules.canConfirm(AgentAccount(name: "   \n", provider: .codex)))
        #expect(EditorDraftRules.canConfirm(AgentAccount(name: " Codex ", provider: .codex)))
    }

    @Test("A custom agent needs at least one window; a built-in agent does not")
    func customNeedsWindow() {
        #expect(!EditorDraftRules.canConfirm(AgentAccount(name: "Mine", provider: .manual)))
        #expect(EditorDraftRules.canConfirm(AgentAccount(name: "Mine", provider: .manual, manualWindows: [weeklyWindow()])))
        #expect(EditorDraftRules.canConfirm(AgentAccount(name: "Codex", provider: .codex)))
    }

    @Test("Saving trims the name and notes, and drops blank settings and blank symbols")
    func normalizesDraft() {
        let draft = AgentAccount(
            name: "  Codex  ",
            provider: .codex,
            symbolName: "  ",
            notes: " hello \n",
            settings: ["homePath": "   ", "cliPath": " /usr/local/bin/codex "]
        )
        let saved = EditorDraftRules.normalized(draft)
        #expect(saved.name == "Codex")
        #expect(saved.notes == "hello")
        #expect(saved.settings == ["cliPath": "/usr/local/bin/codex"])
        #expect(saved.symbolName == nil)
    }

    @Test("Window titles are trimmed when saved")
    func trimsWindowTitles() {
        let draft = AgentAccount(name: "Mine", provider: .manual, manualWindows: [weeklyWindow(title: "  Gym limit ")])
        #expect(EditorDraftRules.normalized(draft).manualWindows.first?.title == "Gym limit")
    }

    @Test("Opening and closing without edits is not a change")
    func noChangeWithoutEdits() {
        let account = AgentAccount(name: "Codex", provider: .codex)
        #expect(!EditorDraftRules.hasChanges(account, comparedTo: account))
    }

    @Test("A stray space is not a change, while a new name is")
    func straySpaceIsNotChange() {
        let original = AgentAccount(name: "Codex", provider: .codex)
        var draft = original
        draft.name = "Codex "
        #expect(!EditorDraftRules.hasChanges(draft, comparedTo: original))
        draft.name = "Codex 2"
        #expect(EditorDraftRules.hasChanges(draft, comparedTo: original))
    }

    @Test("A blank data-source field is the same as a missing one")
    func blankSettingIsNoChange() {
        let original = AgentAccount(name: "Codex", provider: .codex, settings: ["homePath": "/tmp/codex"])
        var draft = original
        draft.settings["cliPath"] = "   "
        #expect(!EditorDraftRules.hasChanges(draft, comparedTo: original))
    }

    @Test("Changing a data-source value, a window’s used share or the tint is a change")
    func realEditsAreChanges() {
        let original = AgentAccount(name: "Codex", provider: .codex, tintHex: nil)
        var setting = original
        setting.settings["homePath"] = "/tmp/codex"
        #expect(EditorDraftRules.hasChanges(setting, comparedTo: original))

        var tint = original
        tint.tintHex = "#FF3B30"
        #expect(EditorDraftRules.hasChanges(tint, comparedTo: original))

        let manual = AgentAccount(name: "Mine", provider: .manual, manualWindows: [weeklyWindow(used: 10)])
        var used = manual
        used.manualWindows[0].usedPercent = 11
        #expect(EditorDraftRules.hasChanges(used, comparedTo: manual))
    }

    @Test("Adding commits the normalized draft as a new account")
    func addCommit() {
        let draft = AgentAccount(name: " Codex ", provider: .codex)
        guard case .add(let account)? = EditorCommit.make(for: .add, draft: draft) else {
            Issue.record("Adding a valid draft must produce an add commit.")
            return
        }
        #expect(account.name == "Codex")
        #expect(account.id == draft.id)
    }

    @Test("Saving an edit commits an update for the same account")
    func updateCommit() {
        let account = AgentAccount(name: "Codex", provider: .codex)
        #expect(EditorCommit.make(for: .edit(account.id), draft: account) == .update(account))
    }

    @Test("A draft that may not be saved produces no commit")
    func invalidDraftHasNoCommit() {
        #expect(EditorCommit.make(for: .add, draft: AgentAccount(name: " ", provider: .codex)) == nil)
        #expect(EditorCommit.make(for: .add, draft: AgentAccount(name: "Mine", provider: .manual)) == nil)
    }

    @Test("Adding starts at the gallery; editing starts at the form, or at a notice when the agent is gone")
    func initialStage() {
        #expect(EditorStage.initial(for: .add, accountExists: false) == .gallery)
        #expect(EditorStage.initial(for: .edit(UUID()), accountExists: true) == .form)
        #expect(EditorStage.initial(for: .edit(UUID()), accountExists: false) == .missing)
    }

    @Test("Leaving an unchanged draft happens at once; leaving a changed one asks first")
    func exitSteps() {
        #expect(EditorExitStep.make(leaving: .close, hasChanges: false) == .perform(.close))
        #expect(EditorExitStep.make(leaving: .gallery, hasChanges: false) == .perform(.gallery))
        #expect(EditorExitStep.make(leaving: .close, hasChanges: true) == .confirmDiscard(.close))
        #expect(EditorExitStep.make(leaving: .gallery, hasChanges: true) == .confirmDiscard(.gallery))
    }

    @Test("Saving keeps a change made to the agent while the sheet was open, when the sheet did not change that field")
    func mergeKeepsChangesMadeElsewhere() {
        let original = AgentAccount(name: "Codex", provider: .codex, isEnabled: true, notes: "Work")
        // Disabled from the Agent menu while the sheet was open; in the sheet the user only renamed the agent.
        var current = original
        current.isEnabled = false
        var draft = original
        draft.name = "Codex Work"
        let saved = EditorDraftRules.merged(draft: draft, original: original, current: current)
        #expect(saved.name == "Codex Work")
        #expect(saved.isEnabled == false)
        #expect(saved.notes == "Work")
    }

    @Test("A field the user changed in the sheet is saved, even when the agent also changed")
    func mergeKeepsTheUsersEdit() {
        let original = AgentAccount(name: "Codex", provider: .codex, isEnabled: true)
        var draft = original
        draft.isEnabled = false
        let saved = EditorDraftRules.merged(draft: draft, original: original, current: original)
        #expect(saved.isEnabled == false)
    }

    @Test("The stored agent’s order and creation are never taken from the draft")
    func mergeKeepsStoredOrder() {
        let original = AgentAccount(name: "Codex", provider: .codex, sortIndex: 1)
        var current = original
        current.sortIndex = 3
        var draft = original
        draft.sortIndex = 0
        draft.name = "Codex 2"
        let saved = EditorDraftRules.merged(draft: draft, original: original, current: current)
        #expect(saved.id == original.id)
        #expect(saved.sortIndex == 3)
        #expect(saved.name == "Codex 2")
    }

    @Test("Saving a draft without edits writes the agent as the model holds it now")
    func mergeWithoutEditsIsTheStoredAgent() {
        let original = AgentAccount(name: "Codex", provider: .codex)
        var current = original
        current.isEnabled = false
        #expect(EditorDraftRules.merged(draft: original, original: original, current: current) == current)
    }
}

/// A fixed clock for the editor’s tests.
let editorTestNow = Date(timeIntervalSince1970: 1_800_000_000)
