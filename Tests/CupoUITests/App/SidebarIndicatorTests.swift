import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Sidebar status symbols")
struct SidebarIndicatorTests {
    private let window = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.42)
    private let now = Date(timeIntervalSince1970: 1_791_734_000)
    private let locale = Locale(identifier: "en_US_POSIX")

    /// The indicator for `isEnabled`, `status` and `window`, with the display settings the sidebar uses.
    private func make(isEnabled: Bool = true, status: SnapshotStatus?, window: QuotaWindow?,
                      mode: UsageDisplayMode = .remaining) -> SidebarIndicator {
        SidebarIndicator.make(isEnabled: isEnabled, status: status, mostConstrained: window,
                              mode: mode, locale: locale, now: now)
    }

    @Test("A paused agent shows the pause symbol whatever its status")
    func paused() {
        let indicator = make(isEnabled: false, status: .failed("Timed out."), window: window)
        #expect(indicator == .paused)
        #expect(indicator.spokenText == "Paused")
    }

    @Test("Each status other than ok replaces the ring with its symbol")
    func statusSymbols() {
        let needsSignIn = make(status: .needsAuthentication("Sign in."), window: window)
        #expect(needsSignIn == .status(symbol: "person.crop.circle.badge.exclamationmark", needsAttention: true, spoken: "Needs sign-in"))

        let unavailable = make(status: .unavailable("No limits."), window: window)
        #expect(unavailable == .status(symbol: "minus.circle", needsAttention: false, spoken: "Unavailable"))

        let failed = make(status: .failed("Timed out."), window: window)
        #expect(failed == .status(symbol: "exclamationmark.triangle.fill", needsAttention: true, spoken: "Timed out."))
    }

    @Test("A healthy enabled agent shows the ring of its most constrained window in the chosen display mode")
    func ring() {
        let remaining = make(status: .ok, window: window, mode: .remaining)
        #expect(remaining == .ring(usedFraction: 0.42, gaugeFraction: 1 - 0.42, mode: .remaining,
                                   spoken: "5-hour window, 58 percent left, Reset time unknown"))

        let used = make(status: .ok, window: window, mode: .used)
        #expect(used == .ring(usedFraction: 0.42, gaugeFraction: 0.42, mode: .used,
                              spoken: "5-hour window, 42 percent used, Reset time unknown"))
    }

    @Test("The ring is spoken as its window, so a sidebar row says how much of that window is left")
    func ringIsSpokenAsItsWindow() {
        let indicator = make(status: .ok, window: window)
        #expect(indicator.spokenText == "5-hour window, 58 percent left, Reset time unknown")
    }

    @Test("With no status problem, a missing window and an unread agent show nothing")
    func nothing() {
        #expect(make(status: .ok, window: nil) == .none)
        #expect(make(status: nil, window: nil) == .none)
        #expect(SidebarIndicator.none.spokenText == nil)
    }

    @Test("A ring is used when no status is known yet but a window exists")
    func ringWithoutStatus() {
        #expect(make(status: nil, window: window) == .ring(usedFraction: 0.42, gaugeFraction: 1 - 0.42, mode: .remaining,
                                                           spoken: "5-hour window, 58 percent left, Reset time unknown"))
    }

    @Test("Only an indicator with nothing to say leaves its chip, and so its space, empty")
    func chipIsDrawnOnlyWhenThereIsSomethingToShow() {
        #expect(SidebarIndicator.none.drawsChip == false)
        #expect(SidebarIndicator.paused.drawsChip)
        #expect(SidebarIndicator.ring(usedFraction: 0.42, gaugeFraction: 0.58, mode: .remaining, spoken: "x").drawsChip)
        #expect(SidebarIndicator.status(symbol: "minus.circle", needsAttention: false, spoken: "Unavailable").drawsChip)
    }
}
