import Testing
import CupoCore
@testable import CupoUI

@Suite("Agent card layout and staleness")
struct AgentCardLayoutTests {
    private func window(_ id: String, group: String? = nil) -> QuotaWindow {
        QuotaWindow(id: id, kind: .fiveHour, title: id, group: group, usedFraction: 0.1)
    }

    @Test("No window gives the empty layout")
    func none() {
        #expect(AgentCardLayout.make(windows: []) == .empty)
    }

    @Test("One ungrouped window gives one large gauge")
    func oneWindow() {
        #expect(AgentCardLayout.make(windows: [window("five_hour")]) == .single)
    }

    @Test("Two ungrouped windows sit side by side")
    func twoWindows() {
        #expect(AgentCardLayout.make(windows: [window("five_hour"), window("weekly")]) == .pair)
    }

    @Test("Three or more windows give the grouped list")
    func threeWindows() {
        let windows = [window("five_hour"), window("weekly"), window("monthly")]
        #expect(AgentCardLayout.make(windows: windows) == .list)
    }

    @Test("A single grouped window gives the gauges, under its group heading")
    func groupedSingle() {
        #expect(AgentCardLayout.make(windows: [window("gemini-5h", group: "Gemini Models")]) == .gaugeGroups)
    }

    @Test("Two windows where one is grouped give the gauges under their headings")
    func pairWithGroup() {
        let windows = [window("five_hour"), window("gemini-weekly", group: "Gemini Models")]
        #expect(AgentCardLayout.make(windows: windows) == .gaugeGroups)
    }

    @Test("A blank group name is no group, as WindowRanking treats it")
    func blankGroup() {
        #expect(AgentCardLayout.make(windows: [window("five_hour", group: "   ")]) == .single)
        #expect(AgentCardLayout.make(windows: [window("five_hour", group: ""), window("weekly")]) == .pair)
    }

    @Test("Windows are stale only when a failure keeps them beneath it")
    func staleness() {
        let windows = [window("five_hour")]
        #expect(AgentCardLayout.windowsAreStale(status: .ok, windows: windows) == false)
        #expect(AgentCardLayout.windowsAreStale(status: nil, windows: windows) == false)
        #expect(AgentCardLayout.windowsAreStale(status: .failed("The request timed out."), windows: windows))
        #expect(AgentCardLayout.windowsAreStale(status: .needsAuthentication("Sign in."), windows: windows))
        #expect(AgentCardLayout.windowsAreStale(status: .failed("No data."), windows: []) == false)
    }

    @Test("Only an enabled agent with no reading yet shows the loading indicator")
    func loading() {
        #expect(AgentCardLayout.showsLoading(hasSnapshot: false, isEnabled: true))
        #expect(AgentCardLayout.showsLoading(hasSnapshot: false, isEnabled: false) == false)
        #expect(AgentCardLayout.showsLoading(hasSnapshot: true, isEnabled: true) == false)
    }

    @Test("A card with no windows says so only when the refresh did not fail")
    func noWindowsNote() {
        #expect(AgentCardLayout.showsNoWindowsNote(status: .ok))
        #expect(AgentCardLayout.showsNoWindowsNote(status: nil))
        #expect(AgentCardLayout.showsNoWindowsNote(status: .failed("Timed out.")) == false)
        #expect(AgentCardLayout.showsNoWindowsNote(status: .needsAuthentication("Sign in.")) == false)
    }

    @Test("The forecast footer is hidden for every status other than ok, because its reading is stale")
    func forecastFooterNeedsAnOkStatus() {
        #expect(AgentCardLayout.showsForecastFooter(status: .ok, isEnabled: true))
        #expect(AgentCardLayout.showsForecastFooter(status: nil, isEnabled: true))
        #expect(AgentCardLayout.showsForecastFooter(status: .failed("Timed out."), isEnabled: true) == false)
        #expect(AgentCardLayout.showsForecastFooter(status: .needsAuthentication("Sign in."), isEnabled: true) == false)
        #expect(AgentCardLayout.showsForecastFooter(status: .unavailable("No limits."), isEnabled: true) == false)
    }

    @Test("A paused agent has no forecast footer, even when its last reading is ok")
    func pausedAgentHasNoForecastFooter() {
        #expect(AgentCardLayout.showsForecastFooter(status: .ok, isEnabled: false) == false)
        #expect(AgentCardLayout.showsForecastFooter(status: nil, isEnabled: false) == false)
    }

    @Test("A paused agent with no reading shows the paused note; a read or an enabled agent does not")
    func pausedNote() {
        #expect(AgentCardLayout.showsPausedNote(hasSnapshot: false, isEnabled: false))
        #expect(AgentCardLayout.showsPausedNote(hasSnapshot: false, isEnabled: true) == false)
        #expect(AgentCardLayout.showsPausedNote(hasSnapshot: true, isEnabled: false) == false)
        #expect(AgentCardLayout.showsPausedNote(hasSnapshot: true, isEnabled: true) == false)
    }
}
