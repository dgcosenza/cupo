import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Connection test outcome")
struct ConnectionOutcomeTests {
    private let descriptor = ProviderCatalog.codex
    private let locale = Locale(identifier: "en_US_POSIX")

    @Test("A window found is one line with its headline, its status and its reset time")
    func windowFound() {
        let reset = editorTestNow.addingTimeInterval(14_700)
        let window = QuotaWindow(
            id: "five_hour", kind: .fiveHour, title: "5-hour window",
            usedFraction: 0.22, resetsAt: reset, duration: 18_000
        )
        let outcome = ConnectionOutcome.make(
            .success(ProviderReading(windows: [window], source: .liveAPI)),
            descriptor: descriptor
        )
        guard case .windows(let windows) = outcome else {
            Issue.record("A reading with a window must give the windows.")
            return
        }
        let line = ConnectionWindowLine.line(for: windows[0], now: editorTestNow, locale: locale, mode: .remaining)
        #expect(windows.count == 1)
        #expect(line.summary == "5-hour window — 78% left · Resets in 4h 05m")
        #expect(line.absoluteReset == ResetDescriber.absolute(reset, now: editorTestNow, locale: locale))
    }

    @Test("The result keeps the windows, so the countdown reads the time it is shown at, not the time the test finished")
    func countdownFollowsTheClock() {
        let window = QuotaWindow(
            id: "five_hour", kind: .fiveHour, title: "5-hour window",
            usedFraction: 0.22, resetsAt: editorTestNow.addingTimeInterval(14_700), duration: 18_000
        )
        let outcome = ConnectionOutcome.make(
            .success(ProviderReading(windows: [window], source: .liveAPI)),
            descriptor: descriptor
        )
        guard case .windows(let windows) = outcome else {
            Issue.record("A reading with a window must give the windows.")
            return
        }
        let later = editorTestNow.addingTimeInterval(600)
        let line = ConnectionWindowLine.line(for: windows[0], now: later, locale: locale, mode: .remaining)
        #expect(line.summary == "5-hour window — 78% left · Resets in 3h 55m")
    }

    @Test("Each window gets its own line, in the order the provider reported them")
    func severalWindowsKeepTheirOrder() {
        let weekly = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.5)
        let fiveHour = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.1)
        let outcome = ConnectionOutcome.make(
            .success(ProviderReading(windows: [weekly, fiveHour], source: .liveAPI)),
            descriptor: descriptor
        )
        guard case .windows(let windows) = outcome else {
            Issue.record("A reading with windows must give the windows.")
            return
        }
        // Used but without a reset time, a window reads as unknown.
        let summaries = windows.map {
            ConnectionWindowLine.line(for: $0, now: editorTestNow, locale: locale, mode: .used).summary
        }
        #expect(summaries == [
            "Weekly — 50% used · Reset time unknown",
            "5-hour window — 10% used · Reset time unknown",
        ])
    }

    @Test("A disabled window has no percentage and no reset time")
    func disabledWindow() {
        let window = QuotaWindow(id: "claude", kind: .fiveHour, title: "5-hour window", usedFraction: 0, isDisabled: true)
        let line = ConnectionWindowLine.line(for: window, now: editorTestNow, locale: locale, mode: .remaining)
        #expect(line.summary == "5-hour window — Not applicable right now")
        #expect(line.absoluteReset == nil)
    }

    @Test("A window without a reset time shows the provider’s note, and no clock time")
    func noResetTime() {
        let window = QuotaWindow(
            id: "gemini", kind: .fiveHour, title: "5-hour window",
            usedFraction: 0, note: "Starts with your next message"
        )
        let line = ConnectionWindowLine.line(for: window, now: editorTestNow, locale: locale, mode: .remaining)
        #expect(line.summary == "5-hour window — 100% left · Starts with your next message")
        #expect(line.absoluteReset == nil)
    }

    @Test("The used mode shows the used percentage")
    func usedMode() {
        let window = QuotaWindow(
            id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.22,
            resetsAt: editorTestNow.addingTimeInterval(14_700), duration: 604_800
        )
        let line = ConnectionWindowLine.line(for: window, now: editorTestNow, locale: locale, mode: .used)
        #expect(line.summary == "Weekly — 22% used · Resets in 4h 05m")
    }

    @Test("A reading without windows says so")
    func noWindows() {
        let outcome = ConnectionOutcome.make(
            .success(ProviderReading(windows: [], source: .liveAPI)),
            descriptor: descriptor
        )
        #expect(outcome == .noWindows)
    }

    @Test("A sign-in problem carries the agent’s sign-in hint")
    func signInProblemHasHint() {
        let outcome = ConnectionOutcome.make(.failure(.needsAuthentication("Signed out.")), descriptor: descriptor)
        #expect(outcome == ConnectionOutcome.failed(SnapshotStatus.needsAuthentication("Signed out."), hint: descriptor.signInHint))
    }

    @Test("Other failures carry no sign-in hint, because signing in again would not help")
    func otherFailureHasNoHint() {
        let outcome = ConnectionOutcome.make(.failure(.network("The connection failed.")), descriptor: descriptor)
        #expect(outcome == ConnectionOutcome.failed(SnapshotStatus.failed("The connection failed."), hint: nil))
    }

    @Test("The test control is busy only while the test runs")
    func checkState() {
        #expect(ConnectionCheck.testing.isTesting)
        #expect(!ConnectionCheck.idle.isTesting)
        #expect(!ConnectionCheck.finished(.noWindows).isTesting)
    }
}

@Suite("Data source values")
struct DataSourceDraftTests {
    @Test("An empty field stores nothing, so its key is removed")
    func emptyFieldRemovesKey() {
        #expect(DataSourceDraft.storedValue("") == nil)
    }

    @Test("A typed value is stored as it was typed, so that spaces can be typed; trimming happens on save")
    func typedValueIsKept() {
        #expect(DataSourceDraft.storedValue("~/.codex") == "~/.codex")
        #expect(DataSourceDraft.storedValue("  ") == "  ")
    }
}
