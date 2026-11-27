import Foundation
import CupoCore

/// The rules the editor applies to its draft: what may be saved, what counts as a change and what the model receives.
/// The views only display these results, so each rule can be tested without a window.
enum EditorDraftRules {
    /// The name without its surrounding white space.
    static func trimmedName(_ draft: AgentAccount) -> String {
        draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `true` when the draft may be saved: it has a name, and an agent tracked by hand has at least one window.
    static func canConfirm(_ draft: AgentAccount) -> Bool {
        guard !trimmedName(draft).isEmpty else { return false }
        return !ProviderCatalog.descriptor(for: draft.provider).isManuallyTracked || !draft.manualWindows.isEmpty
    }

    /// The draft as it is saved: names, notes and window titles trimmed, blank data-source values and blank symbols removed.
    static func normalized(_ draft: AgentAccount) -> AgentAccount {
        var account = draft
        account.name = trimmedName(draft)
        account.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        account.settings = draft.settings.reduce(into: [String: String]()) { kept, entry in
            let value = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                kept[entry.key] = value
            }
        }
        let symbol = draft.symbolName?.trimmingCharacters(in: .whitespacesAndNewlines)
        account.symbolName = symbol?.isEmpty == false ? symbol : nil
        account.manualWindows = draft.manualWindows.map { window in
            var trimmed = window
            trimmed.title = window.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed
        }
        return account
    }

    /// `true` when the draft differs from the original once both are normalized, so a stray space is not a change.
    static func hasChanges(_ draft: AgentAccount, comparedTo original: AgentAccount) -> Bool {
        normalized(draft) != normalized(original)
    }

    /// The account Save writes: the fields the user changed in the sheet, applied over the agent as the model holds it
    /// now. A field the sheet did not change keeps the model’s value, so a change made elsewhere while the sheet was
    /// open (Disable from the Agent menu, for example) is not undone. The stored order and creation are never taken
    /// from the draft.
    static func merged(draft: AgentAccount, original: AgentAccount, current: AgentAccount) -> AgentAccount {
        var merged = current
        merged.name = edited(draft.name, original.name, current.name)
        merged.symbolName = edited(draft.symbolName, original.symbolName, current.symbolName)
        merged.tintHex = edited(draft.tintHex, original.tintHex, current.tintHex)
        merged.isEnabled = edited(draft.isEnabled, original.isEnabled, current.isEnabled)
        merged.notes = edited(draft.notes, original.notes, current.notes)
        merged.settings = edited(draft.settings, original.settings, current.settings)
        merged.manualWindows = edited(draft.manualWindows, original.manualWindows, current.manualWindows)
        return merged
    }

    /// The draft’s value when the sheet changed it, otherwise the value the model holds now.
    private static func edited<Value: Equatable>(
        _ draftValue: Value, _ originalValue: Value, _ currentValue: Value
    ) -> Value {
        draftValue == originalValue ? currentValue : draftValue
    }
}

/// The model call that a confirmed draft makes. Adding and editing differ only in that call.
enum EditorCommit: Equatable {
    case add(AgentAccount)
    case update(AgentAccount)

    /// The call for `mode` with the normalized draft, or `nil` when the draft may not be saved.
    static func make(for mode: EditorMode, draft: AgentAccount) -> EditorCommit? {
        guard EditorDraftRules.canConfirm(draft) else { return nil }
        let account = EditorDraftRules.normalized(draft)
        switch mode {
        case .add:
            return .add(account)
        case .edit:
            return .update(account)
        }
    }
}

/// The screen the sheet is showing.
enum EditorStage: Equatable {
    /// The provider gallery of "Add Agent".
    case gallery
    /// The form of a new or an existing agent.
    case form
    /// The notice shown when the agent being edited no longer exists.
    case missing

    /// The first screen for `mode`: the gallery for a new agent, the form for a saved one, and a notice for one that was deleted.
    static func initial(for mode: EditorMode, accountExists: Bool) -> EditorStage {
        switch mode {
        case .add:
            return .gallery
        case .edit:
            return accountExists ? .form : .missing
        }
    }
}

/// Leaving a screen of the sheet: closing it, or going back from a new agent’s form to the gallery.
enum EditorExit: Equatable {
    case close
    case gallery
}

/// What happens when the user leaves: at once, or after they confirm that their changes may be discarded.
enum EditorExitStep: Equatable {
    case perform(EditorExit)
    case confirmDiscard(EditorExit)

    /// Leaving an unchanged draft happens at once; leaving a changed one asks first.
    static func make(leaving exit: EditorExit, hasChanges: Bool) -> EditorExitStep {
        hasChanges ? .confirmDiscard(exit) : .perform(exit)
    }
}
