#if DEBUG
import Foundation
import CupoCore

/// Steps 9 and 10: the clock format changes the AM/PM marker of the reset times, and a click in the menu bar popover
/// selects its agent in the main window.
extension SelfTestScenario {
    /// Opens the Settings window, chooses 24-hour, then 12-hour. A reset time loses its AM/PM marker in the 24-hour form and
    /// has the locale's marker in the 12-hour form. Each form is checked on the Overview, through the clock times its cards
    /// carry, and on an agent's detail, where the clock times are drawn as text that the accessibility tree reads.
    func switchClock() async -> SelfTestOutcome {
        // A retried attempt finds the window it opened already on screen, and opens no second one.
        if driver.window(titled: "Settings") == nil {
            openPreview(.settings(tab: nil))
        }
        let opened = await driver.waitUntil(8) {
            driver.window(titled: "Settings") != nil && driver.element(AccessibilityID.settingsClockFormat) != nil
        }
        guard opened, let picker = driver.element(AccessibilityID.settingsClockFormat) else {
            return .fail("The Settings window did not open with its time format picker.")
        }
        if router.selection != .overview {
            _ = await selectOverview()
        }
        let markers = SelfTestClock.markers(for: ClockFormat.twelveHour.locale(from: .current))
        guard !markers.isEmpty else {
            return .fail("The locale defines no AM or PM markers, so the 12-hour form cannot be checked.")
        }
        guard await driver.choosePopUpOption("24-hour", popUp: picker, inWindowTitled: "Settings", until: {
            model.settings.clockFormat == .twentyFourHour
        }) else {
            return .fail("The time format picker did not choose 24-hour.")
        }
        guard await driver.waitUntil(3, { !overviewClockTimes().isEmpty }) else {
            return .fail("The Overview shows no reset time with a clock.")
        }
        let twentyFour = overviewClockTimes()
        guard twentyFour.allSatisfy({ !SelfTestClock.hasMarker($0, markers: markers) }) else {
            return .fail("In 24-hour form a reset time on the Overview still shows an AM/PM marker: "
                + "“\(twentyFour.joined(separator: "”, “"))”.")
        }
        guard let detailTwentyFour = await openDetailWithClockTimes() else {
            return .fail("The detail of an agent does not draw its reset times in 24-hour form.")
        }
        guard detailTwentyFour.allSatisfy({ !SelfTestClock.hasMarker($0, markers: markers) }) else {
            return .fail("In 24-hour form the detail still draws an AM/PM marker: "
                + "“\(detailTwentyFour.joined(separator: "”, “"))”.")
        }
        guard await selectOverview() else {
            return .fail("The Overview could not be selected again.")
        }
        guard await driver.choosePopUpOption("12-hour", popUp: picker, inWindowTitled: "Settings", until: {
            model.settings.clockFormat == .twelveHour
        }) else {
            return .fail("The time format picker did not choose 12-hour.")
        }
        let marked = await driver.waitUntil(3) {
            let times = overviewClockTimes()
            return !times.isEmpty && times.allSatisfy { SelfTestClock.hasMarker($0, markers: markers) }
        }
        let twelve = overviewClockTimes()
        guard marked else {
            return .fail("In 12-hour form a reset time on the Overview has no AM/PM marker: "
                + "“\(twelve.joined(separator: "”, “"))”.")
        }
        guard let detailTwelve = await openDetailWithClockTimes() else {
            return .fail("The detail of an agent does not draw its reset times in 12-hour form.")
        }
        guard detailTwelve.allSatisfy({ SelfTestClock.hasMarker($0, markers: markers) }) else {
            return .fail("In 12-hour form the detail draws a reset time without an AM/PM marker: "
                + "“\(detailTwelve.joined(separator: "”, “"))”.")
        }
        _ = await selectOverview()
        let sample24 = twentyFour.first ?? ""
        let sample12 = twelve.first ?? ""
        return .pass("24-hour shows “\(sample24)” with no marker; 12-hour shows “\(sample12)” with one. "
            + "All \(twelve.count) reset times on the Overview follow the choice, and so do the reset times of an agent’s detail.")
    }

    /// The clock times of the reset lines that the Overview's cards show, read from the cards' identifiers.
    func overviewClockTimes() -> [String] {
        guard let main = driver.mainWindow() else { return [] }
        return main.collect { SelfTestID.cardAgent(in: $0.identifier) != nil }
            .flatMap { SelfTestID.cardClockTimes(in: $0.identifier) }
    }

    /// The clock times that the windows of agent `id` show at the moment, as the model writes them.
    func expectedClockTimes(for id: UUID) -> [String] {
        model.displayWindows(for: id, at: model.now).compactMap { window in
            WindowPresentation(window: window, mode: model.settings.displayMode,
                               locale: model.settings.displayLocale, now: model.now).absoluteTime
        }
    }

    /// Shows the detail of the first enabled agent that has a reset time, and waits until every clock time its windows show
    /// is drawn on that detail. Returns those times, or `nil` when there is no such agent or they are not drawn in time.
    func openDetailWithClockTimes() async -> [String]? {
        guard let account = model.accounts.first(where: { $0.isEnabled && !expectedClockTimes(for: $0.id).isEmpty }),
              let row = driver.element(AccessibilityID.agentRow(account.id)) else {
            return nil
        }
        let expected = expectedClockTimes(for: account.id)
        guard await driver.select(row, until: { router.selection == .agent(account.id) }) else {
            return nil
        }
        let drawn = await driver.waitUntil(3) {
            let texts = mainTexts()
            return expected.allSatisfy { texts.contains($0) }
        }
        return drawn ? expected : nil
    }

    /// Selects the Overview row of the sidebar, and reports whether the Overview is the page shown afterwards.
    func selectOverview() async -> Bool {
        guard let overview = driver.element(AccessibilityID.overviewRow) else { return false }
        return await driver.select(overview, until: { router.selection == .overview })
    }

    /// A click on an agent's block in the menu bar popover selects that agent in the main window.
    func menuBarSelectsAgent() async -> SelfTestOutcome {
        guard let account = model.accounts.first(where: \.isEnabled) else {
            return .fail("No enabled agent is listed in the menu bar.")
        }
        if driver.window(titled: "Menu Bar") == nil {
            openPreview(.menubar)
        }
        let listed = await driver.waitUntil(8) {
            driver.window(titled: "Menu Bar") != nil && driver.element(AccessibilityID.menuBarAgent(account.id)) != nil
        }
        guard listed, let block = driver.element(AccessibilityID.menuBarAgent(account.id)) else {
            return .fail("The menu bar window does not show “\(account.name)”.")
        }
        guard await driver.press(block, until: { router.selection == .agent(account.id) }) else {
            return .fail("A click on “\(account.name)” did not select it in the main window.")
        }
        guard await driver.waitUntil(3, { mainWindowTitle().hasPrefix(account.name) }) else {
            return .fail("The main window is titled “\(mainWindowTitle())”, not “\(account.name)”.")
        }
        return .pass("A click on “\(account.name)” in the menu bar selected it. "
            + "The main window is titled “\(mainWindowTitle())”.")
    }
}
#endif
