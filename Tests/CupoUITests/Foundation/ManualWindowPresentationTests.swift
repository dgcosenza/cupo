import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Hand-maintained windows and token figures in a presentation")
struct ManualWindowPresentationTests {
    /// The instant the presentations are read at: 12:53:00 in Buenos Aires, a whole minute, so that the reset times offset from it are
    /// exact countdowns. Reset times are offsets from it, so no test reads the clock.
    private let now = Date(timeIntervalSince1970: 1_791_733_980)
    private let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_GB"))

    private func window(
        note: String? = nil,
        used: Double = 0,
        resetIn: TimeInterval? = 432_000,
        disabled: Bool = false,
        reading: ReadingState = .current,
        tokensUsed: Int? = nil,
        estimatedTokensLeft: Int? = nil
    ) -> QuotaWindow {
        QuotaWindow(
            id: "manual:weekly",
            kind: .weekly,
            title: "Weekly",
            usedFraction: used,
            resetsAt: resetIn.map { now.addingTimeInterval($0) },
            duration: 604_800,
            isDisabled: disabled,
            note: note,
            tokensUsed: tokensUsed,
            estimatedTokensLeft: estimatedTokensLeft,
            reading: reading
        )
    }

    private func presentation(_ window: QuotaWindow, mode: UsageDisplayMode = .remaining) -> WindowPresentation {
        WindowPresentation(window: window, mode: mode, locale: locale, now: now)
    }

    @Test("Only a window whose reading is missing is one never entered, whatever its note says")
    func notEnteredRecognition() {
        #expect(ManualWindowNote.isNotEntered(window(note: "Not entered yet", reading: .missing)))
        #expect(ManualWindowNote.isNotEntered(window(note: "Not entered yet", reading: .current)) == false)
        #expect(ManualWindowNote.isNotEntered(window(reading: .outdated)) == false)
    }

    @Test("A window never entered reads as a dash with its note and its countdown, not as a zero, and is not faded")
    func notEnteredPresentation() {
        let result = presentation(window(note: "Not entered yet", resetIn: 432_000, reading: .missing))
        #expect(result.hasReading == false)
        #expect(result.value == "—")
        #expect(result.caption.isEmpty)
        #expect(result.statusLine == "Not entered yet")
        #expect(result.resetLine == "Resets in 5d 00h")
        #expect(result.absoluteTime != nil)
        #expect(result.isDisabled == false)
        #expect(result.usedFraction == 0)
        #expect(result.accessibilityLabel == "Weekly, Not entered yet, resets in 5 days")
    }

    @Test("A window whose period has ended reads as a dash with its own note, and is spoken as not updated")
    func outdatedPresentation() {
        let result = presentation(window(note: WindowNotes.notUpdatedSinceReset, resetIn: 7_800, reading: .outdated))
        #expect(result.hasReading == false)
        #expect(result.value == "—")
        #expect(result.statusLine == "Not updated since the last reset")
        #expect(result.resetLine == "Resets in 2h 10m")
        #expect(result.accessibilityLabel == "Weekly, Not updated since the last reset, resets in 2 hours 10 minutes")
    }

    @Test("A window never entered reads the same in used mode, since it has no share either way")
    func notEnteredInUsedMode() {
        let result = presentation(window(note: "Not entered yet", reading: .missing), mode: .used)
        #expect(result.value == "—")
        #expect(result.caption.isEmpty)
    }

    @Test("A window that has been entered keeps its figure and its reset line")
    func enteredPresentation() {
        let result = presentation(window(used: 0.22, resetIn: 432_000))
        #expect(result.hasReading)
        #expect(result.resetLine == nil)
        #expect(result.value == "78%")
        #expect(result.caption == "left")
        #expect(result.statusLine == "Resets in 5d 00h")
        #expect(result.absoluteTime != nil)
    }

    @Test("The token figures are the one-line summary, with the estimate marked by the approximation sign")
    func tokenFigures() {
        let result = presentation(window(used: 0.85, tokensUsed: 14_200_000, estimatedTokensLeft: 2_500_000))
        #expect(result.tokenLine == "≈ 2.5M tokens left · 14.2M used on this Mac")
    }

    @Test("Without an estimate, only the tokens used are given")
    func tokensUsedOnly() {
        let result = presentation(window(used: 0.05, tokensUsed: 14_200_000))
        #expect(result.tokenLine == "14.2M tokens used on this Mac")
    }

    @Test("A window without tokens, a disabled window and a window never entered carry no figures")
    func noFigures() {
        #expect(presentation(window(used: 0.5)).tokenLine == nil)
        #expect(presentation(window(used: 0.5, disabled: true, tokensUsed: 9_000)).tokenLine == nil)
        #expect(presentation(window(note: "Not entered yet", reading: .missing, tokensUsed: 9_000)).tokenLine == nil)
        #expect(presentation(window(used: 0.5, reading: .outdated, tokensUsed: 9_000)).tokenLine == nil)
    }

    @Test("A window whose reset has passed loses its figures with its usage")
    func resetPassedDropsFigures() {
        let result = presentation(window(used: 0.7, resetIn: -60, tokensUsed: 9_000, estimatedTokensLeft: 3_000))
        #expect(result.tokenLine == nil)
    }
}
