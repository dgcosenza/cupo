import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Forecast symbols")
struct ForecastPresentationTests {
    @Test("Each outlook has its own symbol")
    func symbols() {
        #expect(ForecastPresentation.symbolName(for: .notEnoughData) == "clock")
        #expect(ForecastPresentation.symbolName(for: .idle) == "moon.zzz")
        #expect(ForecastPresentation.symbolName(for: .onTrack) == "chart.line.uptrend.xyaxis")
        #expect(ForecastPresentation.symbolName(for: .tight) == "exclamationmark.circle")
        #expect(ForecastPresentation.symbolName(for: .willRunOut) == "flame")
        #expect(ForecastPresentation.symbolName(for: .exhausted) == "xmark.octagon")
    }
}

@Suite("Forecast footer sentence")
struct ForecastFooterTextTests {
    private let weekly = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.5)

    @Test("A card with one ungrouped window reads the forecast alone")
    func singleWindow() {
        let text = ForecastFooterText.make(window: weekly, windowCount: 1, sentence: "On pace to reach 64% by the reset")
        #expect(text == "On pace to reach 64% by the reset")
    }

    @Test("A card with several windows names the window the forecast describes")
    func severalWindows() {
        let text = ForecastFooterText.make(window: weekly, windowCount: 2, sentence: "On pace to reach 64% by the reset")
        #expect(text == "Weekly · On pace to reach 64% by the reset")
    }

    @Test("A grouped window is named with its group, even on a card with one window")
    func groupedWindow() {
        let grouped = QuotaWindow(id: "gemini-weekly", kind: .weekly, title: "Weekly", group: "Gemini Models", usedFraction: 1)
        #expect(ForecastFooterText.make(window: grouped, windowCount: 4, sentence: "Limit reached")
                == "Gemini Models · Weekly · Limit reached")
        #expect(ForecastFooterText.make(window: grouped, windowCount: 1, sentence: "Limit reached")
                == "Gemini Models · Weekly · Limit reached")
    }

    @Test("A blank group label is no group, so the window is named only when the card has several")
    func blankGroup() {
        let blank = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", group: "   ", usedFraction: 0.5)
        #expect(ForecastFooterText.make(window: blank, windowCount: 1, sentence: "No recent usage") == "No recent usage")
        #expect(ForecastFooterText.make(window: blank, windowCount: 2, sentence: "No recent usage")
                == "Weekly · No recent usage")
    }

    @Test("A bare sentence names no window, even when the card would name it or the window is grouped")
    func bareSentence() {
        let grouped = QuotaWindow(id: "gemini-weekly", kind: .weekly, title: "Weekly", group: "Gemini Models", usedFraction: 1)
        #expect(ForecastFooterText.make(window: weekly, windowCount: 2, sentence: "On pace to reach 64% by the reset",
                                        namesWindow: false) == "On pace to reach 64% by the reset")
        #expect(ForecastFooterText.make(window: grouped, windowCount: 4, sentence: "Limit reached", namesWindow: false)
                == "Limit reached")
    }
}

@Suite("Forecast footer defaults")
struct ForecastFooterDefaultsTests {
    @Test("A footer built without a window count names no window, as the detail panel’s footer expects")
    func defaultWindowCount() {
        let weekly = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.5)
        let footer = ForecastFooter(window: weekly, history: [], now: Date(timeIntervalSince1970: 0),
                                    readingDate: Date(timeIntervalSince1970: 0))
        #expect(footer.windowCount == 1)
        #expect(ForecastFooterText.make(window: weekly, windowCount: footer.windowCount, sentence: "No recent usage")
                == "No recent usage")
    }
}
