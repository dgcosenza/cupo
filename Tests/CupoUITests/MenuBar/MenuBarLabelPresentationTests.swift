import Testing
import CupoCore
@testable import CupoUI

@Suite("Menu bar label wording")
struct MenuBarLabelPresentationTests {
    /// A summary of one enabled agent whose 5-hour window is 22% used, read through the Core as the item reads it.
    private func summary(used: Double, style: MenuBarStyle = .mostConstrained) -> MenuBarSummary {
        let account = MenuBarFixture.account("Claude Code")
        let snapshot = MenuBarFixture.snapshot(for: account, windows: [
            MenuBarFixture.window(used: used),
        ])
        var settings = AppSettings()
        settings.menuBarStyle = style
        return MenuBarSummary.make(accounts: [account], snapshots: [account.id: snapshot], settings: settings,
                                   now: MenuBarFixture.now)
    }

    @Test("The remaining share is described in the words the window uses")
    func remainingMode() {
        let description = MenuBarLabelPresentation.accessibilityLabel(for: summary(used: 0.22), mode: .remaining)
        #expect(description == "Cupo, Claude Code, 5-hour window, 78 percent left")
    }

    @Test("The used share is described when the settings show used")
    func usedMode() {
        let description = MenuBarLabelPresentation.accessibilityLabel(for: summary(used: 0.22), mode: .used)
        #expect(description == "Cupo, Claude Code, 5-hour window, 22 percent used")
    }

    @Test("An icon-only item still describes the number it draws, because it has no text to read")
    func iconOnlyStillDescribesTheGauge() {
        let iconOnly = summary(used: 0.22, style: .iconOnly)
        #expect(iconOnly.text == nil)
        #expect(MenuBarLabelPresentation.accessibilityLabel(for: iconOnly, mode: .remaining)
            == "Cupo, Claude Code, 5-hour window, 78 percent left")
    }

    @Test("Without any reading the item says there is no usage data yet")
    func noData() {
        let empty = MenuBarSummary.make(accounts: [], snapshots: [:], settings: AppSettings(), now: MenuBarFixture.now)
        #expect(MenuBarLabelPresentation.accessibilityLabel(for: empty, mode: .remaining) == "Cupo, no usage data yet")
    }

    @Test("Usage too small to show is not read as a full window")
    func tinyUsage() {
        let description = MenuBarLabelPresentation.accessibilityLabel(for: summary(used: 0.004), mode: .remaining)
        #expect(description == "Cupo, Claude Code, 5-hour window, more than 99 percent left")
    }

    @Test("An exhausted window reads as nothing left")
    func exhausted() {
        let description = MenuBarLabelPresentation.accessibilityLabel(for: summary(used: 1), mode: .remaining)
        #expect(description == "Cupo, Claude Code, 5-hour window, 0 percent left")
    }
}
