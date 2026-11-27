import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Forecast footer names a window as typed")
struct ForecastFooterTitleTests {
    /// The characters shown for `markdown` when it is read inline, as the footer’s text is read.
    private func displayed(_ markdown: String) -> String? {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let attributed = try? AttributedString(markdown: markdown, options: options) else { return nil }
        return String(attributed.characters)
    }

    @Test("A custom window name with formatting characters is escaped before the sentence is read as Markdown")
    func customNameIsEscaped() {
        let window = QuotaWindow(id: "manual:team", kind: .custom, title: "Team *beta*", usedFraction: 0.2)
        let text = ForecastFooterText.make(window: window, windowCount: 2, sentence: "No recent usage")
        #expect(text == "Team \\*beta\\* · No recent usage")
        #expect(displayed(text) == "Team *beta* · No recent usage")
    }

    @Test("A grouped custom name is escaped as well")
    func groupedNameIsEscaped() {
        let window = QuotaWindow(id: "manual:team", kind: .custom, title: "Limit_1", group: "Gym [A]",
                                 usedFraction: 0.2)
        let text = ForecastFooterText.make(window: window, windowCount: 1, sentence: "Limit reached")
        #expect(displayed(text) == "Gym [A] · Limit_1 · Limit reached")
    }

    @Test("A plain window name is unchanged")
    func plainNameUnchanged() {
        let window = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.2)
        #expect(ForecastFooterText.make(window: window, windowCount: 2, sentence: "No recent usage") == "Weekly · No recent usage")
    }
}
