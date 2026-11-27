import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Token breakdown of a window")
struct TokenBreakdownRowsTests {
    /// The instant every rule is judged at. The window resets two hours after it, so no test reads the clock.
    private let now = Date(timeIntervalSince1970: 1_791_734_000)

    private func window(
        tally: TokenTally?,
        reading: ReadingState = .current,
        isDisabled: Bool = false,
        resetsIn: TimeInterval = 7_200
    ) -> QuotaWindow {
        QuotaWindow(
            id: "five_hour",
            kind: .fiveHour,
            title: "5-hour window",
            usedFraction: 0.4,
            resetsAt: now.addingTimeInterval(resetsIn),
            duration: 18_000,
            isDisabled: isDisabled,
            tokensUsed: tally?.fresh,
            reading: reading,
            tokenBreakdown: tally
        )
    }

    @Test("The four counts come in the order input, output, written to cache and re-read from cache, in compact figures")
    func rowsInOrder() {
        let tally = TokenTally(input: 1_200_000, output: 310_000, cacheRead: 3_150_000_000, cacheWrite: 45_000)
        let rows = TokenBreakdownRows.rows(for: window(tally: tally), now: now)
        #expect(rows == [
            UsageFact(label: "Input", value: "1.2M"),
            UsageFact(label: "Output", value: "310k"),
            UsageFact(label: "Written to cache", value: "45k"),
            UsageFact(label: "Re-read from cache", value: "3.15B"),
        ])
    }

    @Test("A window with no breakdown has no rows")
    func noBreakdownNoRows() {
        #expect(TokenBreakdownRows.rows(for: window(tally: nil), now: now) == nil)
    }

    @Test("A disabled window, or one without a current reading, has no rows, as it has no token line")
    func disabledOrUnreadHasNoRows() {
        let tally = TokenTally(input: 10, output: 20)
        #expect(TokenBreakdownRows.rows(for: window(tally: tally, isDisabled: true), now: now) == nil)
        #expect(TokenBreakdownRows.rows(for: window(tally: tally, reading: .outdated), now: now) == nil)
    }

    @Test("A window whose reset has passed has no rows, because its counts belong to an earlier period")
    func resetWindowHasNoRows() {
        let tally = TokenTally(input: 10, output: 20)
        #expect(TokenBreakdownRows.rows(for: window(tally: tally, resetsIn: -60), now: now) == nil)
    }

    @Test("A zero count reads as zero in every row")
    func zeroCountsReadAsZero() {
        let rows = TokenBreakdownRows.rows(for: window(tally: TokenTally(input: 0, output: 0)), now: now)
        #expect(rows?.map(\.value) == ["0", "0", "0", "0"])
    }
}
