import Testing
@testable import CupoUI

@Suite("Whether a countdown rolls to its next figure")
struct CountdownRollTests {
    @Test("A countdown of an hour or more rolls by the minute, when movement is allowed")
    func coarseCountdownRolls() {
        #expect(CountdownText.roll(remaining: 3_600, allowsMovement: true) == .byMinute)
        #expect(CountdownText.roll(remaining: 86_400, allowsMovement: true) == .byMinute)
    }

    @Test("A countdown under an hour ticks every second and never rolls")
    func fineCountdownDoesNotRoll() {
        #expect(CountdownText.roll(remaining: 3_599, allowsMovement: true) == .none)
        #expect(CountdownText.roll(remaining: 42, allowsMovement: true) == .none)
    }

    @Test("Nothing rolls when movement is not allowed")
    func noRollWithoutMovement() {
        #expect(CountdownText.roll(remaining: 7_200, allowsMovement: false) == .none)
    }
}
