#if DEBUG
import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Self-test card identifiers")
struct SelfTestIDTests {
    private let id = UUID(uuidString: "6F3C2B1A-0000-4000-8000-00000000ABCD")!

    @Test("A card's identifier carries the clock times of its windows after its agent")
    func cardCarriesTimes() {
        let identifier = SelfTestID.card(id, clockTimes: ["Today 17:49", "Sunday 04:59"])
        #expect(identifier == "overview-card-6F3C2B1A-0000-4000-8000-00000000ABCD|clock=Today 17:49;Sunday 04:59")
        #expect(SelfTestID.cardAgent(in: identifier) == id)
        #expect(SelfTestID.cardClockTimes(in: identifier) == ["Today 17:49", "Sunday 04:59"])
    }

    @Test("A card with no clock time names its agent and carries no times")
    func cardWithoutTimes() {
        let identifier = SelfTestID.card(id, clockTimes: [])
        #expect(SelfTestID.cardAgent(in: identifier) == id)
        #expect(SelfTestID.cardClockTimes(in: identifier).isEmpty)
    }

    @Test("Identifiers that are not a card name no agent and no time")
    func otherIdentifiers() {
        #expect(SelfTestID.cardAgent(in: nil) == nil)
        #expect(SelfTestID.cardAgent(in: "agent-row-6F3C2B1A-0000-4000-8000-00000000ABCD") == nil)
        #expect(SelfTestID.cardAgent(in: "overview-card-not-a-uuid") == nil)
        #expect(SelfTestID.cardClockTimes(in: "overview-card-6F3C2B1A-0000-4000-8000-00000000ABCD") == [])
    }

    @Test("A card identifier written by the release format still names its agent")
    func releaseFormat() {
        let identifier = AccessibilityID.overviewCard(id)
        #expect(identifier == "overview-card-6F3C2B1A-0000-4000-8000-00000000ABCD")
        #expect(SelfTestID.cardAgent(in: identifier) == id)
    }
}
#endif
