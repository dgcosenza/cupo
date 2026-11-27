import Foundation
import Testing
@testable import CupoUI

@Suite("Text shown as typed")
struct MarkdownLiteralTests {
    /// The characters a Markdown reader shows for `markdown` when it is read inline, as `Text` reads a localization key.
    private func displayed(_ markdown: String) -> String? {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let attributed = try? AttributedString(markdown: markdown, options: options) else { return nil }
        return String(attributed.characters)
    }

    @Test("A title without formatting characters is unchanged, so its localization key keeps its spelling")
    func plainTitlesAreUnchanged() {
        #expect(MarkdownLiteral.escape("5-hour window") == "5-hour window")
        #expect(MarkdownLiteral.escape("Weekly · Opus") == "Weekly · Opus")
        #expect(MarkdownLiteral.escape("Gemini 2.5 Pro") == "Gemini 2.5 Pro")
        #expect(MarkdownLiteral.escape("Limit 1-2 (beta)") == "Limit 1-2 (beta)")
    }

    @Test("Each formatting character gets a backslash in front of it")
    func formattingIsEscaped() {
        #expect(MarkdownLiteral.escape("Team *beta*") == "Team \\*beta\\*")
        #expect(MarkdownLiteral.escape("a_b") == "a\\_b")
    }

    @Test("Read as Markdown, the escaped text shows exactly the characters the user typed")
    func escapedTextShowsAsTyped() {
        let typed = [
            "Team *beta* [docs](https://example.com) `code`",
            "a_b__c",
            "AT&amp;T",
            "<b>bold</b> and <https://example.com>",
            "~~struck~~",
            "back\\slash",
            "![image](x.png)",
            "Visit https://example.com or www.example.com",
            "mail someone@example.com",
        ]
        for title in typed {
            let shown = displayed(MarkdownLiteral.escape(title)) ?? "unparsed"
            #expect(shown == title, "Escaped \(MarkdownLiteral.escape(title)) shows \(shown), not \(title)")
        }
    }

    @Test("Without the escape, the same title would lose its formatting characters, so the escape is what keeps them")
    func unescapedTitleIsReadAsFormatting() {
        #expect(displayed("Team *beta*") == "Team beta")
        #expect(displayed(MarkdownLiteral.escape("Team *beta*")) == "Team *beta*")
    }
}
