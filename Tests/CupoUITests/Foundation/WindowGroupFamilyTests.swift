import Testing
import CupoCore
@testable import CupoUI

@Suite("Window group families")
struct WindowGroupFamilyTests {
    /// The two families Antigravity reports, as its facts name them.
    private let facts = [
        UsageFact(label: "Gemini Models", value: "Gemini Flash, Gemini Pro"),
        UsageFact(label: "Claude and GPT models", value: "Claude Opus, Claude Sonnet, GPT-OSS"),
        UsageFact(label: "Reset credits", value: "2 available"),
    ]

    @Test("A heading names the agents of the fact that carries its group name")
    func headingPairsTheFact() {
        #expect(WindowGroupFamily.heading(for: "Gemini Models", facts: facts)
            == WindowGroupFamily.Heading(name: "Gemini Models", members: "Gemini Flash, Gemini Pro"))
        #expect(WindowGroupFamily.heading(for: "Claude and GPT models", facts: facts).members
            == "Claude Opus, Claude Sonnet, GPT-OSS")
    }

    @Test("A heading with no fact of its name has no members")
    func headingWithoutFact() {
        #expect(WindowGroupFamily.heading(for: "Weekly", facts: facts).members == nil)
        #expect(WindowGroupFamily.heading(for: "Gemini Models", facts: []).members == nil)
    }

    @Test("A blank fact value gives no members, and the value is trimmed when it is shown")
    func blankAndPaddedValues() {
        let blank = [UsageFact(label: "Gemini Models", value: "   ")]
        #expect(WindowGroupFamily.heading(for: "Gemini Models", facts: blank).members == nil)

        let padded = [UsageFact(label: "Gemini Models", value: "  Gemini Pro \n")]
        #expect(WindowGroupFamily.heading(for: "Gemini Models", facts: padded).members == "Gemini Pro")
    }

    @Test("The facts that a shown group names are left out of the detail's list")
    func remainingFactsLeaveOutThePairedFacts() {
        let remaining = WindowGroupFamily.remainingFacts(
            facts,
            groupNames: ["Gemini Models", "Claude and GPT models"]
        )
        #expect(remaining == [UsageFact(label: "Reset credits", value: "2 available")])
    }

    @Test("A fact whose group is not shown stays in the list")
    func unshownGroupKeepsItsFact() {
        let remaining = WindowGroupFamily.remainingFacts(facts, groupNames: ["Gemini Models"])
        #expect(remaining.count == 2)
        #expect(remaining.contains(UsageFact(label: "Claude and GPT models", value: "Claude Opus, Claude Sonnet, GPT-OSS")))
    }

    @Test("A fact with a blank value is not shown beside its heading, so it stays in the list")
    func blankFactStays() {
        let blank = [UsageFact(label: "Gemini Models", value: " ")]
        #expect(WindowGroupFamily.remainingFacts(blank, groupNames: ["Gemini Models"]) == blank)
    }

    @Test("With no group shown, every fact stays in the list")
    func noGroupsKeepsEverything() {
        #expect(WindowGroupFamily.remainingFacts(facts, groupNames: []) == facts)
    }
}
