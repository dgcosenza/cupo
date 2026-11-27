import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// A refresh gives its window the fresh tokens its logs record, and keeps all four counts in the breakdown (E4.5).
@MainActor
@Suite struct EngineTokenBreakdownTests {
    private let now = EngineFixtures.start

    @Test func aWindowWhoseLogsAreMostlyCachedContextShowsTheFreshTokensAndTheWholeBreakdown() async {
        let stamp = Int(now.timeIntervalSince1970 - 100)
        let window = QuotaWindow(id: "five", kind: .custom, title: "five", usedFraction: 0.42,
                                 resetsAt: now.addingTimeInterval(9_000), duration: 18_000)
        let harness = TokenFiguresHarness(reading: ProviderReading(windows: [window], source: .liveAPI),
                                          reader: TestLogReader(files: [TokenFiguresHarness.log]))
        // 50 fresh input, 10 output, 5 cache-write tokens, and 3 000 000 tokens re-read from the prompt cache.
        harness.files.setFile(TokenFiguresHarness.log, "t=\(stamp) in=50 out=10 cr=3000000 cw=5\n",
                              modified: now.addingTimeInterval(-100))

        await harness.refresh()

        let five = harness.windows.first
        #expect(five?.tokensUsed == 65)
        #expect(five?.tokenBreakdown == TokenTally(input: 50, output: 10, cacheRead: 3_000_000, cacheWrite: 5))
        // 65 × 0.58 ÷ 0.42 is 89.8, rounded to 90.
        #expect(five?.estimatedTokensLeft == 90)
    }
}
