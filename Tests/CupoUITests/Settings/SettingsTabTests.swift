import Testing
import CupoCore
@testable import CupoUI

@Suite("Settings tabs")
struct SettingsTabTests {
    @Test("A requested tab name selects that tab")
    func requestedNames() {
        #expect(SettingsTab(requested: "privacy") == .privacy)
        #expect(SettingsTab(requested: "menubar") == .menubar)
        #expect(SettingsTab(requested: "about") == .about)
    }

    @Test("No request, or a name that is not a tab, selects nothing")
    func nothingSelected() {
        #expect(SettingsTab(requested: nil) == nil)
        #expect(SettingsTab(requested: "billing") == nil)
        #expect(SettingsTab(requested: "General") == nil)
    }

    @Test("The tab names are exactly the names --show settings accepts, in the same order")
    func matchesLaunchOptions() {
        #expect(SettingsTab.allCases.map(\.rawValue) == LaunchOptions.settingsTabs)
    }

    @Test("Every tab has its label and a distinct symbol")
    func titlesAndSymbols() {
        #expect(SettingsTab.allCases.map(\.title) == ["General", "Menu Bar", "Notifications", "Privacy & Data", "About"])
        #expect(Set(SettingsTab.allCases.map(\.symbolName)).count == SettingsTab.allCases.count)
    }
}
