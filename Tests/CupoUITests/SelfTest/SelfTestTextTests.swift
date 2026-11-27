#if DEBUG
import Foundation
import Testing
@testable import CupoUI

@Suite("Self-test text matching")
struct SelfTestTextTests {
    @Test("A sidebar row names its agent by the name alone")
    func rowWithNameOnly() {
        #expect(SelfTestText.namesAgent("Self-test agent", in: ["Self-test agent"]))
    }

    @Test("A sidebar row names its agent followed by a comma and the indicator")
    func rowWithIndicator() {
        #expect(SelfTestText.namesAgent("Self-test agent", in: ["Self-test agent, 78 percent left"]))
    }

    @Test("A longer name is another agent, not the one it begins with")
    func longerNameIsAnotherAgent() {
        #expect(SelfTestText.namesAgent("Self-test agent", in: ["Self-test agent 2"]) == false)
        #expect(SelfTestText.namesAgent("Self-test agent 2", in: ["Self-test agent"]) == false)
        #expect(SelfTestText.namesAgent("Self-test agent 2", in: ["Self-test agent 2 copy"]) == false)
    }

    @Test("Any text of a row may carry the name, and no text names nothing")
    func anyText() {
        #expect(SelfTestText.namesAgent("Self-test agent", in: ["Claude Code", "Self-test agent"]))
        #expect(SelfTestText.namesAgent("Self-test agent", in: []) == false)
        #expect(SelfTestText.namesAgent("Self-test agent", in: ["Claude Code"]) == false)
    }

    @Test("A name that contains a comma is matched whole")
    func nameWithComma() {
        #expect(SelfTestText.namesAgent("Team, beta", in: ["Team, beta"]))
        #expect(SelfTestText.namesAgent("Team, beta", in: ["Team, beta, 78 percent left"]))
        #expect(SelfTestText.namesAgent("Team, beta", in: ["Team, gamma"]) == false)
    }
}
#endif
