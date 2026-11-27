import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Agent card rules for facts, the forecast window and the start note")
struct AgentCardRulesTests {
    private let now = Date(timeIntervalSince1970: 1_791_734_000)

    private var six: [UsageFact] {
        (1...6).map { UsageFact(label: "Fact \($0)", value: "\($0)") }
    }

    private func window(_ id: String, used: Double, note: String? = nil,
                        reading: ReadingState = .current) -> QuotaWindow {
        QuotaWindow(id: id, kind: .weekly, title: "Weekly", usedFraction: used,
                    resetsAt: now.addingTimeInterval(3_600), note: note, reading: reading)
    }

    @Test("A card with no windows lists at most four facts, in the order the provider gives them")
    func emptyCardFactsAreCapped() {
        #expect(AgentCardLayout.maximumEmptyCardFacts == 4)
        #expect(AgentCardLayout.emptyCardFacts(six, status: .ok) == Array(six.prefix(4)))
        let three = Array(six.prefix(3))
        #expect(AgentCardLayout.emptyCardFacts(three, status: .ok) == three)
    }

    @Test("Facts appear only for a reading that is ok; a failed or signed-out reading lists none")
    func emptyCardFactsNeedAnOkReading() {
        #expect(AgentCardLayout.emptyCardFacts(six, status: .failed("The request timed out.")).isEmpty)
        #expect(AgentCardLayout.emptyCardFacts(six, status: .needsAuthentication("Sign in.")).isEmpty)
        #expect(AgentCardLayout.emptyCardFacts(six, status: nil) == Array(six.prefix(4)))
        #expect(AgentCardLayout.emptyCardFacts([], status: .ok).isEmpty)
    }

    @Test("The forecast describes the most constrained window with a current reading, and never one without")
    func forecastSkipsWindowsWithoutACurrentReading() {
        let current = window("weekly", used: 0.3)
        let missing = window("five_hour", used: 0, note: "Not entered yet", reading: .missing)
        let outdated = window("monthly", used: 0, note: "Not updated since the last reset", reading: .outdated)
        #expect(AgentCardLayout.forecastWindow([missing, current, outdated])?.id == "weekly")
        #expect(AgentCardLayout.forecastWindow([missing, outdated]) == nil)
        #expect(AgentCardLayout.forecastWindow([]) == nil)
    }

    @Test("No update prompt while every window has a current reading, or there are no windows")
    func noPromptWhenEverythingIsCurrent() {
        #expect(UpdatePrompt.make(windows: [window("weekly", used: 0.3)]) == nil)
        #expect(UpdatePrompt.make(windows: []) == nil)
    }

    @Test("A window never entered asks the person to start tracking")
    func startPromptForMissingWindows() {
        let missing = window("five_hour", used: 0, note: "Not entered yet", reading: .missing)
        #expect(UpdatePrompt.make(windows: [missing, missing]) == .start)
        #expect(UpdatePrompt.make(windows: [missing, window("weekly", used: 0.3)]) == .start)
    }

    @Test("A window that has reset asks the person to keep tracking, as prominently as a missing one")
    func resumePromptForOutdatedWindows() {
        let outdated = window("weekly", used: 0, note: "Not updated since the last reset", reading: .outdated)
        #expect(UpdatePrompt.make(windows: [outdated]) == .resume)
        #expect(UpdatePrompt.make(windows: [outdated, window("five_hour", used: 0.2)]) == .resume)
        #expect(UpdatePrompt.resume.text != UpdatePrompt.start.text)
        #expect(UpdatePrompt.start.text == "Enter your current usage to start tracking.")
    }
}
