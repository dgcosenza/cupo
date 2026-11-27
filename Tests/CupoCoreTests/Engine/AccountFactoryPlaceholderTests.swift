import Foundation
import Testing
@testable import CupoCore

/// A window whose reset nobody has set is a placeholder: it has no reset time to show and no schedule to forecast from (E4.7).
@Suite struct AccountFactoryPlaceholderTests {
    /// 2026-10-12T12:00:00Z.
    private let october = Date(timeIntervalSince1970: 1_791_806_400)

    @Test func theDefaultWindowsOfAHandMaintainedAgentArePlaceholders() {
        let account = AccountFactory.makeAccount(kind: .geminiApp, existing: [], now: october)

        let windows = account.manualWindows
        let allPlaceholders = windows.allSatisfy { $0.scheduleIsPlaceholder }
        let noneKnown = windows.allSatisfy { $0.knownNextReset(after: october) == nil }
        #expect(windows.count == 2)
        #expect(allPlaceholders)
        #expect(noneKnown)
    }

    @Test func everyWindowOfATemplateIsAPlaceholder() {
        let account = AccountFactory.makeAccount(template: AgentTemplateCatalog.chatGPT, existing: [], now: october)

        let windows = account.manualWindows
        let allPlaceholders = windows.allSatisfy { $0.scheduleIsPlaceholder }
        #expect(windows.count == 2)
        #expect(allPlaceholders)
    }

    @Test func aPlaceholderHasNoKnownResetButKeepsItsLength() throws {
        let account = AccountFactory.makeAccount(template: AgentTemplateCatalog.cursor, existing: [], now: october)

        let window = try #require(account.manualWindows.first)
        #expect(window.knownNextReset(after: october) == nil)
        #expect(window.periodLength(at: october) == 31 * 86_400)
    }

    @Test func aScheduleThatIsSetIsKnown() {
        var window = AccountFactory.makeAccount(template: AgentTemplateCatalog.cursor, existing: [], now: october)
            .manualWindows[0]
        window.scheduleIsPlaceholder = false

        #expect(window.knownNextReset(after: october) == window.nextReset(after: october))
    }
}
