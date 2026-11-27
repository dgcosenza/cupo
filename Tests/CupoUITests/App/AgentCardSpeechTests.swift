import Foundation
import Testing
import CupoCore
@testable import CupoUI

@MainActor
@Suite("The spoken sentence of an Overview card")
struct AgentCardSpeechTests {
    /// 15:40 UTC on 12 October 2026, read in UTC so that the clock time is the same on every machine.
    private let resetAt = Date(timeIntervalSince1970: 1_791_763_200 + 15 * 3_600 + 40 * 60)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    @Test("The clock time follows the chosen format: twelve hours with AM or PM, or twenty-four hours")
    func clockTimeFollowsTheFormat() {
        let twelve = ClockTimeText.make(resetAt, locale: ClockFormat.twelveHour.locale(from: Locale(identifier: "en_US")),
                                        calendar: utc)
        #expect(twelve.hasPrefix("3:40"))
        #expect(twelve.hasSuffix("PM"))

        let twentyFour = ClockTimeText.make(resetAt, locale: ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_US")),
                                            calendar: utc)
        #expect(twentyFour == "15:40")
    }

    @Test("A window with a reset time says when it resets, after its own sentence")
    func windowSaysItsResetClockTime() {
        let sentence = AgentCardSpeech.make(
            name: "Claude Code",
            subtitle: "Anthropic · Updated 2m ago",
            plan: "Max",
            status: nil,
            windows: [
                AgentCardSpeech.Window(label: "5-hour window, 78 percent left, resets in 4 hours 5 minutes",
                                       clockTime: "3:40 PM"),
            ]
        )
        #expect(sentence.hasPrefix("Claude Code, Anthropic · Updated 2m ago, Max plan, 5-hour window"))
        #expect(sentence.contains("resets in 4 hours 5 minutes, resets at 3:40 PM"))
    }

    @Test("A window without a reset time says nothing about a clock time, and blank parts are left out")
    func windowWithoutAResetHasNoClockTime() {
        let sentence = AgentCardSpeech.make(
            name: "Codex",
            subtitle: "",
            plan: nil,
            status: "",
            windows: [AgentCardSpeech.Window(label: "Weekly, Not entered yet", clockTime: nil)]
        )
        #expect(sentence == "Codex, Weekly, Not entered yet")
        #expect(sentence.contains("resets at") == false)
    }

    @Test("A failed refresh adds its status to the sentence, so VoiceOver hears why the card shows what it shows")
    func statusIsSpoken() {
        let sentence = AgentCardSpeech.make(
            name: "Gemini CLI",
            subtitle: "Google · Last updated 3h ago",
            plan: nil,
            status: "Sign in to Gemini CLI to see usage.",
            windows: []
        )
        #expect(sentence == "Gemini CLI, Google · Last updated 3h ago, Sign in to Gemini CLI to see usage.")
    }
}
