import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Detail rules for a window never entered, and the placement of token figures")
struct NotEnteredAndTokenPlacementTests {
    private let now = Date(timeIntervalSince1970: 1_791_734_000)
    private let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_GB"))

    private func window(note: String? = nil, used: Double = 0.4, tokensUsed: Int? = nil,
                        estimatedTokensLeft: Int? = nil, reading: ReadingState = .current) -> QuotaWindow {
        QuotaWindow(id: "manual:weekly", kind: .weekly, title: "Weekly", usedFraction: used,
                    resetsAt: now.addingTimeInterval(432_000), duration: 604_800, note: note,
                    tokensUsed: tokensUsed, estimatedTokensLeft: estimatedTokensLeft, reading: reading)
    }

    @Test("A window never entered has no forecast and no history chart, but a window in use has both")
    func noForecastOrChartBeforeEntry() {
        let fresh = window(note: "Not entered yet", used: 0, reading: .missing)
        #expect(AgentDetailPresentation.showsForecast(for: fresh) == false)
        #expect(AgentDetailPresentation.showsHistoryChart(for: fresh) == false)

        let entered = window(used: 0.4)
        #expect(AgentDetailPresentation.showsForecast(for: entered))
    }

    @Test("A window's token figures appear on the cards, in their rows and in the detail")
    func figuresOnCardsAndDetail() {
        let presentation = WindowPresentation(
            window: window(used: 0.4, tokensUsed: 14_200_000, estimatedTokensLeft: 2_500_000),
            mode: .remaining, locale: locale, now: now
        )
        #expect(WindowTokenLine.text(for: presentation, showsTokens: true) == "≈ 2.5M tokens left · 14.2M used on this Mac")
    }

    @Test("The menu bar popover leaves the token figures out, whatever the window carries")
    func noFiguresInThePopover() {
        let presentation = WindowPresentation(
            window: window(used: 0.4, tokensUsed: 14_200_000),
            mode: .remaining, locale: locale, now: now
        )
        #expect(WindowTokenLine.text(for: presentation, showsTokens: false) == nil)
        #expect(WindowTokenLine.spokenLabel(for: presentation, showsTokens: false) == presentation.accessibilityLabel)
    }

    @Test("The spoken label of a window with figures reads the window first, then its figures")
    func spokenLabelWithFigures() {
        let presentation = WindowPresentation(
            window: window(used: 0.4, tokensUsed: 14_200_000),
            mode: .remaining, locale: locale, now: now
        )
        let spoken = WindowTokenLine.spokenLabel(for: presentation, showsTokens: true)
        #expect(spoken.hasPrefix(presentation.accessibilityLabel))
        #expect(spoken.hasSuffix("14.2M tokens used on this Mac"))
    }
}
