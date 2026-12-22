import Foundation
import SwiftUI
import CupoCore

/// The accessibility identifiers of the controls that UI tests and the in-app self-test find by name. Every name is kept
/// here, so a control keeps the same identifier wherever it is drawn.
enum AccessibilityID {
    /// "Add Agent…" in the toolbar of the Overview and in the sidebar.
    static let addAgent = "add-agent"
    /// The Overview row of the sidebar.
    static let overviewRow = "overview-row"
    /// One tile of the provider gallery, named by the kind's raw value, such as `gallery-geminiApp`.
    static func gallery(_ kind: ProviderKind) -> String {
        "gallery-\(kind.rawValue)"
    }
    /// One tile of the gallery for an agent template, named by the template's identifier, such as `gallery-template-cursor`.
    static func galleryTemplate(_ id: String) -> String {
        "gallery-template-\(id)"
    }
    /// The search field above the gallery.
    static let gallerySearch = "gallery-search"
    /// The name field of the editor.
    static let editorName = "editor-name"
    /// The Save or Add Agent button of the editor.
    static let editorConfirm = "editor-confirm"
    /// The Cancel button of the editor.
    static let editorCancel = "editor-cancel"
    /// The Delete Agent button of the editor.
    static let editorDelete = "editor-delete"
    /// One agent row of the sidebar, named by the agent's identifier.
    static func agentRow(_ id: UUID) -> String {
        "agent-row-\(id.uuidString)"
    }
    /// Edit… in the toolbar of an agent.
    static let agentEdit = "agent-edit"
    /// Refresh in the toolbar of an agent.
    static let agentRefresh = "agent-refresh"
    /// Delete in the deletion confirmation.
    static let confirmDelete = "confirm-delete"
    /// Cancel in the deletion confirmation.
    static let cancelDelete = "cancel-delete"
    /// Save in the Update Usage sheet.
    static let usageSave = "usage-save"
    /// The time format picker of the General settings.
    static let settingsClockFormat = "settings-clock-format"
    /// The manual AI-Rewire action in Privacy & Data settings.
    static let runAIRewire = "run-ai-rewire"
    /// The AI-Rewire button in the main window toolbar.
    static let toolbarRunAIRewire = "toolbar-run-ai-rewire"
    /// The AI-Rewire button in the menu bar popover header.
    static let menuBarRunAIRewire = "menubar-run-ai-rewire"
    /// The shared-profile field.
    static let aiRewireProfile = "ai-rewire-profile"
    /// The operating-memory field.
    static let aiRewireMemory = "ai-rewire-memory"
    /// Saves the shared profile.
    static let aiRewireSaveProfile = "ai-rewire-save-profile"
    /// Saves the operating memory.
    static let aiRewireSaveMemory = "ai-rewire-save-memory"
    /// Adds a skill from a local file.
    static let aiRewireAddSkill = "ai-rewire-add-skill"
    /// Replaces a skill from a local file.
    static let aiRewireReplaceSkill = "ai-rewire-replace-skill"
    /// Removes the selected skill.
    static let aiRewireRemoveSkill = "ai-rewire-remove-skill"
    /// Locks or unlocks the selected skill.
    static let aiRewireToggleSkillLock = "ai-rewire-toggle-skill-lock"
    /// The prefix of every agent's card on the Overview; the agent's identifier follows it.
    static let overviewCardPrefix = "overview-card-"
    /// One agent's card on the Overview, named by the agent's identifier.
    static func overviewCard(_ id: UUID) -> String {
        overviewCardPrefix + id.uuidString
    }
    /// Update Usage… in the header of an agent's detail.
    static let agentUpdateUsage = "agent-update-usage"
    /// The Used slider of one window in the Update Usage sheet, named by the window's identifier.
    static func usageUsed(_ id: UUID) -> String {
        "usage-used-\(id.uuidString)"
    }
    /// One agent's block in the menu bar popover, named by the agent's identifier.
    static func menuBarAgent(_ id: UUID) -> String {
        "menubar-agent-\(id.uuidString)"
    }
}

extension View {
    /// Names an agent's card on the Overview. A debug build also carries the clock times that the card's windows show,
    /// which the self-test reads. The card's accessibility element hides those lines behind a spoken summary, and an
    /// identifier is never spoken, so VoiceOver output and the view itself are unchanged. A release build names the card
    /// only, and never evaluates `clockTimes`.
    func overviewCardIdentifier(_ id: UUID, clockTimes: @autoclosure () -> [String]) -> some View {
        #if DEBUG
        accessibilityIdentifier(SelfTestID.card(id, clockTimes: clockTimes()))
        #else
        accessibilityIdentifier(AccessibilityID.overviewCard(id))
        #endif
    }
}
