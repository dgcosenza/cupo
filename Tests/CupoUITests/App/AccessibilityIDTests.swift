import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Accessibility identifiers")
struct AccessibilityIDTests {
    @Test("The fixed identifiers keep the names the self-test looks for")
    func fixedNames() {
        #expect(AccessibilityID.addAgent == "add-agent")
        #expect(AccessibilityID.overviewRow == "overview-row")
        #expect(AccessibilityID.editorName == "editor-name")
        #expect(AccessibilityID.editorConfirm == "editor-confirm")
        #expect(AccessibilityID.editorCancel == "editor-cancel")
        #expect(AccessibilityID.editorDelete == "editor-delete")
        #expect(AccessibilityID.agentEdit == "agent-edit")
        #expect(AccessibilityID.agentRefresh == "agent-refresh")
        #expect(AccessibilityID.confirmDelete == "confirm-delete")
        #expect(AccessibilityID.cancelDelete == "cancel-delete")
        #expect(AccessibilityID.usageSave == "usage-save")
        #expect(AccessibilityID.settingsClockFormat == "settings-clock-format")
    }

    @Test("A gallery tile is named by the kind's raw value, including the hand-maintained kinds")
    func galleryNames() {
        #expect(AccessibilityID.gallery(.geminiApp) == "gallery-geminiApp")
        #expect(AccessibilityID.gallery(.manual) == "gallery-manual")
        #expect(AccessibilityID.gallery(.claudeCode) == "gallery-claudeCode")
    }

    @Test("A sidebar row is named by its agent's identifier")
    func rowNames() {
        let id = UUID(uuidString: "6F3C2B1A-0000-4000-8000-00000000ABCD")!
        #expect(AccessibilityID.agentRow(id) == "agent-row-6F3C2B1A-0000-4000-8000-00000000ABCD")
    }

    @Test("The names the self-test finds on the Overview, the detail, the sheet and the menu bar")
    func screenNames() {
        let id = UUID(uuidString: "6F3C2B1A-0000-4000-8000-00000000ABCD")!
        #expect(AccessibilityID.overviewCard(id) == "overview-card-6F3C2B1A-0000-4000-8000-00000000ABCD")
        #expect(AccessibilityID.overviewCard(id).hasPrefix(AccessibilityID.overviewCardPrefix))
        #expect(AccessibilityID.agentUpdateUsage == "agent-update-usage")
        #expect(AccessibilityID.usageUsed(id) == "usage-used-6F3C2B1A-0000-4000-8000-00000000ABCD")
        #expect(AccessibilityID.menuBarAgent(id) == "menubar-agent-6F3C2B1A-0000-4000-8000-00000000ABCD")
    }
}
