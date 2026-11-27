#if DEBUG
import AppKit
import CupoCore

/// The scripted interface check. Each step drives the app's own windows and controls, then checks the model and the
/// screen. The steps run in order, and a step that cannot proceed reports why and lets the next one try.
@MainActor
final class SelfTestScenario {
    let model: AppModel
    let router: AppRouter
    let openPreview: @MainActor (LaunchOptions.Route) -> Void
    let driver = SelfTestDriver()
    let focus = SelfTestFocus()
    private(set) var steps: [SelfTestStep] = []
    /// The status of each step run so far, by its number, which the steps that depend on it consult.
    private var statuses: [Int: SelfTestStatus] = [:]
    /// The application that held the focus for each inconclusive step, in the order the steps ran.
    private(set) var focusHolders: [String] = []
    /// The agent that step 2 adds, which the later steps operate.
    var agentID: UUID?
    /// The copy that step 6 makes of that agent.
    var copyID: UUID?

    /// The name step 2 gives the new agent.
    static let agentName = "Self-test agent"
    /// The name step 4 gives it.
    static let renamedName = "Self-test agent 2"
    /// The share step 5 enters, in percent.
    static let enteredPercent: Double = 35

    init(model: AppModel, router: AppRouter, openPreview: @escaping @MainActor (LaunchOptions.Route) -> Void) {
        self.model = model
        self.router = router
        self.openPreview = openPreview
    }

    /// The window the steps that work in the main window need key before they start.
    private static func isMainWindow(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue == "main"
    }

    /// Runs every step in order and returns their results. A step that depends on an earlier step which could not run
    /// undisturbed is not run, and is inconclusive too.
    func run() async -> [SelfTestStep] {
        let main: (NSWindow) -> Bool = Self.isMainWindow
        // The clock step works in the Settings window as well as in the main window, so either one counts as the focus.
        let mainOrSettings: (NSWindow) -> Bool = { Self.isMainWindow($0) || $0.title.hasPrefix("Settings") }
        await record(1, "1 The Overview shows one card per demo agent", expects: main) { await overviewShowsEveryAgent() }
        await record(2, "2 Add Agent adds a custom agent named “\(Self.agentName)”", expects: main) {
            await addCustomAgent()
        }
        await record(3, "3 Selecting the agent in the sidebar shows its detail", dependsOn: [2], expects: main) {
            await selectAgent()
        }
        await record(4, "4 Edit renames the agent to “\(Self.renamedName)”", dependsOn: [2], expects: main) {
            await renameAgent()
        }
        await record(5, "5 Update Usage saves a changed window", dependsOn: [2], expects: main) { await updateUsage() }
        await record(6, "6 Duplicate adds a second row", dependsOn: [2], expects: main) { await duplicateAgent() }
        await record(7, "7 Disable pauses the agent and Enable resumes it", dependsOn: [2], expects: main) {
            await pauseAndResume()
        }
        await record(8, "8 Delete asks first: Cancel keeps both agents, Delete removes them", dependsOn: [2],
                     expects: main) { await cancelThenDelete() }
        await record(9, "9 The 24-hour and 12-hour clocks change the AM/PM marker of a reset time", expects: mainOrSettings) {
            await switchClock()
        }
        // The step begins in the menu bar, so any key window will do; the step itself brings the main window forward.
        await record(10, "10 A click on an agent in the menu bar selects it in the main window", dependsOn: [2],
                     expects: { _ in true }) { await menuBarSelectsAgent() }
        return steps
    }

    /// Runs one step with the focus it needs, and records its final outcome. The step runs only once the app holds the
    /// focus with the window it expects key, and its result counts only if the focus still held when it ended. Otherwise the
    /// step is attempted again, up to the limit of `SelfTestRetry`; when every attempt was disturbed the step is inconclusive,
    /// and the application that held the focus is named in the report.
    private func record(_ number: Int, _ name: String, dependsOn: [Int] = [], expects: @escaping (NSWindow) -> Bool,
                        _ body: () async -> SelfTestOutcome) async {
        guard !SelfTestRetry.isBlocked(by: dependsOn, statuses: statuses) else {
            finish(number, name, .inconclusive("Not run: an earlier step it depends on could not run undisturbed."))
            return
        }
        var attempt = 0
        while true {
            attempt += 1
            var result: SelfTestOutcome?
            var focusHeld = false
            if await focus.acquire(expects, driver: driver) {
                result = await body()
                focusHeld = focus.holds(expects)
            }
            if focusHeld, let result {
                finish(number, name, result)
                return
            }
            let holder = focus.holderName()
            if !SelfTestRetry.shouldRetry(attempt: attempt, focusHeld: focusHeld) {
                focusHolders.append(holder)
                finish(number, name, .inconclusive("Could not run undisturbed: the focus was held by “\(holder)”."))
                return
            }
        }
    }

    /// Keeps the result of a step, in the order the steps run, and remembers its status for the steps that depend on it.
    private func finish(_ number: Int, _ name: String, _ outcome: SelfTestOutcome) {
        statuses[number] = outcome.status
        steps.append(SelfTestStep(step: name, status: outcome.status, detail: outcome.detail))
    }

    /// The title of the main window, or an empty string when it is not on screen.
    func mainWindowTitle() -> String {
        driver.mainWindow()?.title ?? ""
    }

    /// `true` when the sidebar row of agent `id` is on screen and names the agent `name`.
    func sidebarRowNames(_ id: UUID, _ name: String) -> Bool {
        guard let row = driver.element(AccessibilityID.agentRow(id)) else { return false }
        return SelfTestText.namesAgent(name, in: driver.texts(of: row))
    }

    // MARK: Step 1

    /// Every saved agent has a card on the Overview, and the Overview is the page the main window shows.
    private func overviewShowsEveryAgent() async -> SelfTestOutcome {
        let loaded = await driver.waitUntil(20) { model.hasLoaded && driver.mainWindow() != nil }
        guard loaded, let main = driver.mainWindow() else {
            return .fail("The main window did not show the saved agents within 20 seconds.")
        }
        let expected = Set(model.accounts.map(\.id))
        let shown = await cardIDs(in: main)
        let missing = expected.subtracting(shown)
        let extra = shown.subtracting(expected)
        guard missing.isEmpty, extra.isEmpty else {
            return .fail("The Overview shows \(shown.count) cards for \(expected.count) agents; "
                + "\(missing.count) agent(s) have no card.")
        }
        guard router.selection == .overview else {
            return .fail("The Overview is not the selected page.")
        }
        return .pass("The Overview shows one card for each of the \(expected.count) agents. "
            + "The window is titled “\(mainWindowTitle())”.")
    }

    /// The agents whose cards are on screen. The Overview draws only the cards in view, so the scroll bar is moved down the
    /// page and the cards seen at each position are added up. Each position is awaited: the scroll bar must report it, and
    /// the cards in view must have stopped changing before they are counted.
    private func cardIDs(in main: AXElement) async -> Set<UUID> {
        var found = visibleCardIDs(in: main)
        guard let scroller = main.first(where: { $0.role == "AXScrollBar" && $0.orientation == "AXVerticalOrientation" }) else {
            return found
        }
        for position in [0.25, 0.5, 0.75, 1.0] {
            scroller.set("AXValue", to: NSNumber(value: position))
            _ = await driver.waitUntil(2) { abs((scroller.number ?? .nan) - position) < 0.01 }
            found.formUnion(await driver.settled { visibleCardIDs(in: main) })
        }
        scroller.set("AXValue", to: NSNumber(value: 0.0))
        _ = await driver.waitUntil(2) { (scroller.number ?? 1) < 0.01 }
        return found
    }

    private func visibleCardIDs(in main: AXElement) -> Set<UUID> {
        Set(main.collect { SelfTestID.cardAgent(in: $0.identifier) != nil }
            .compactMap { SelfTestID.cardAgent(in: $0.identifier) })
    }

    // MARK: Step 2

    /// Add Agent opens the gallery; Custom Agent opens its form; the name and Add Agent make the agent appear in the model
    /// and in the sidebar.
    private func addCustomAgent() async -> SelfTestOutcome {
        // A retried attempt reuses the agent an earlier attempt already added, so the step never adds a second one.
        if let existing = model.accounts.first(where: { $0.name == Self.agentName }) {
            agentID = existing.id
            return await sidebarShowsAgent(existing)
        }
        let before = model.accounts.count
        guard let add = driver.element(AccessibilityID.addAgent) else {
            return .fail("No Add Agent button is on screen.")
        }
        guard await driver.press(add, until: { driver.element(AccessibilityID.gallery(.manual)) != nil }) else {
            return .fail("Add Agent did not open the provider gallery.")
        }
        guard let tile = driver.element(AccessibilityID.gallery(.manual)) else {
            return .fail("The Custom Agent tile is not on screen.")
        }
        guard await driver.press(tile, until: { driver.element(AccessibilityID.editorName) != nil }) else {
            return .fail("Choosing Custom Agent did not open its form.")
        }
        guard let field = driver.element(AccessibilityID.editorName) else {
            return .fail("The name field is not on screen.")
        }
        guard await driver.replaceText(in: field, with: Self.agentName) else {
            return .fail("The name field does not show “\(Self.agentName)”.")
        }
        guard let confirm = driver.element(AccessibilityID.editorConfirm) else {
            return .fail("The Add Agent button of the form is not on screen.")
        }
        guard await driver.press(confirm, until: { model.accounts.count == before + 1 }) else {
            return .fail("Add Agent did not add an agent to the model.")
        }
        guard let account = model.accounts.first(where: { $0.name == Self.agentName }) else {
            return .fail("The model has no agent named “\(Self.agentName)”.")
        }
        agentID = account.id
        return await sidebarShowsAgent(account)
    }

    /// The sidebar row of the new agent names it; the step passes when it does.
    private func sidebarShowsAgent(_ account: AgentAccount) async -> SelfTestOutcome {
        guard await driver.waitUntil(3, { sidebarRowNames(account.id, Self.agentName) }) else {
            return .fail("The sidebar has no row that names the new agent “\(Self.agentName)”.")
        }
        return .pass("“\(Self.agentName)” is in the model, and its sidebar row names it. "
            + "There are \(model.accounts.count) agents.")
    }

    // MARK: Step 3

    /// Selecting the agent's sidebar row shows its detail, and the window is titled with the agent's name.
    private func selectAgent() async -> SelfTestOutcome {
        guard let id = agentID, let account = model.account(id: id) else {
            return .fail("No agent was added in step 2.")
        }
        guard let row = driver.element(AccessibilityID.agentRow(id)) else {
            return .fail("The sidebar row of the agent is not on screen.")
        }
        guard await driver.select(row, until: { router.selection == .agent(id) }) else {
            return .fail("Selecting the row did not show the agent's detail.")
        }
        guard await driver.waitUntil(3, { mainWindowTitle().hasPrefix(account.name) }) else {
            return .fail("The window is titled “\(mainWindowTitle())”, not “\(account.name)”.")
        }
        guard await driver.waitUntil(3, { mainTexts().contains(account.name) }) else {
            return .fail("The detail draws no heading “\(account.name)”.")
        }
        return .pass("The detail of “\(account.name)” is drawn with that heading, and the window is titled "
            + "“\(mainWindowTitle())”.")
    }

    // MARK: Step 4

    /// Edit opens the form with the agent's name. A new name and Save change the model, close the form and retitle the
    /// window.
    private func renameAgent() async -> SelfTestOutcome {
        guard let id = agentID else {
            return .fail("No agent was added in step 2.")
        }
        // A retried attempt whose earlier save took effect checks the result without opening the editor again.
        if model.account(id: id)?.name == Self.renamedName {
            return await renamedAgentShows(id)
        }
        guard let edit = driver.element(AccessibilityID.agentEdit) else {
            return .fail("The Edit button of the agent is not on screen.")
        }
        guard await driver.press(edit, until: { driver.element(AccessibilityID.editorName) != nil }) else {
            return .fail("Edit did not open the editor.")
        }
        guard let field = driver.element(AccessibilityID.editorName) else {
            return .fail("The name field is not on screen.")
        }
        guard await driver.replaceText(in: field, with: Self.renamedName) else {
            return .fail("The name field does not show “\(Self.renamedName)”.")
        }
        guard let save = driver.element(AccessibilityID.editorConfirm) else {
            return .fail("The Save button is not on screen.")
        }
        let saved = await driver.press(save, until: {
            model.account(id: id)?.name == Self.renamedName && driver.element(AccessibilityID.editorName) == nil
        })
        guard saved else {
            return .fail("Save did not rename the agent in the model and close the editor.")
        }
        return await renamedAgentShows(id)
    }

    /// The window title and the sidebar row name the renamed agent; the step passes when both do.
    private func renamedAgentShows(_ id: UUID) async -> SelfTestOutcome {
        guard await driver.waitUntil(3, { mainWindowTitle().hasPrefix(Self.renamedName) }) else {
            return .fail("The window is titled “\(mainWindowTitle())”, not “\(Self.renamedName)”.")
        }
        guard await driver.waitUntil(3, { sidebarRowNames(id, Self.renamedName) }) else {
            return .fail("The sidebar row of the agent does not name it “\(Self.renamedName)”.")
        }
        return .pass("Saved as “\(Self.renamedName)”: the model, the window title and the sidebar row agree.")
    }

    // MARK: Step 5

    /// Update Usage opens its sheet; changing one window's Used slider and saving enters that window only. The detail
    /// then shows one fewer "Not entered yet".
    private func updateUsage() async -> SelfTestOutcome {
        guard let id = agentID, let account = model.account(id: id), let window = account.manualWindows.first else {
            return .fail("No agent with windows was added in step 2.")
        }
        // A retried attempt whose earlier save took effect checks the screen without opening the sheet again.
        let enteredNow = account.manualWindows.filter(\.hasEnteredUsage).count
        let savedEarlier = account.manualWindows.first { $0.id == window.id }.map {
            $0.hasEnteredUsage && abs($0.usedPercent - Self.enteredPercent) < 0.5
        } ?? false
        let enteredBefore = savedEarlier ? enteredNow - 1 : enteredNow
        let notEnteredBefore = account.manualWindows.count - enteredBefore
        if savedEarlier {
            return await enteredUsageShows(notEnteredBefore: notEnteredBefore)
        }
        // A new agent's first reading waits for the scheduler's next pass, so the agent's own Refresh takes it now. The
        // detail draws its windows once the reading has arrived, and the screen is awaited before it is counted.
        if model.snapshot(for: id) == nil, let refresh = driver.element(AccessibilityID.agentRefresh) {
            _ = await driver.press(refresh, until: { model.snapshot(for: id) != nil })
        }
        guard await driver.waitUntil(10, { model.snapshot(for: id) != nil && notEnteredCount() == notEnteredBefore }) else {
            return .fail("Before the change the detail shows \(notEnteredCount()) “Not entered yet”; "
                + "\(notEnteredBefore) window(s) are not entered.")
        }
        guard let open = driver.element(AccessibilityID.agentUpdateUsage) else {
            return .fail("The Update Usage button is not on screen.")
        }
        guard await driver.press(open, until: { driver.element(AccessibilityID.usageSave) != nil }) else {
            return .fail("Update Usage did not open its sheet.")
        }
        guard let slider = driver.element(AccessibilityID.usageUsed(window.id)) else {
            return .fail("The Used slider of the first window is not on screen.")
        }
        guard await driver.setSlider(slider, to: Self.enteredPercent) else {
            return .fail("The Used slider does not take the value \(Int(Self.enteredPercent)).")
        }
        guard let save = driver.element(AccessibilityID.usageSave) else {
            return .fail("The Save button of the sheet is not on screen.")
        }
        let saved = await driver.press(save, until: { driver.element(AccessibilityID.usageSave) == nil })
        guard saved else {
            return .fail("Save did not close the Update Usage sheet.")
        }
        let enteredAfter = model.account(id: id)?.manualWindows.filter(\.hasEnteredUsage).count ?? 0
        guard enteredAfter == enteredBefore + 1 else {
            return .fail("The model has \(enteredAfter) entered window(s) after Save; it had \(enteredBefore).")
        }
        // The value the model keeps is the one the sheet wrote, and the detail draws that share as used.
        let savedPercent = model.account(id: id)?.manualWindows.first { $0.id == window.id }?.usedPercent ?? -1
        guard abs(savedPercent - Self.enteredPercent) < 0.5 else {
            return .fail("The model holds \(savedPercent)% for the changed window; the slider was at "
                + "\(Int(Self.enteredPercent))%.")
        }
        return await enteredUsageShows(notEnteredBefore: notEnteredBefore)
    }

    /// The detail shows one fewer "Not entered yet" than before the save, and draws the entered share as used.
    private func enteredUsageShows(notEnteredBefore: Int) async -> SelfTestOutcome {
        guard await driver.waitUntil(3, { notEnteredCount() == notEnteredBefore - 1 }) else {
            return .fail("After the save the detail shows \(notEnteredCount()) “Not entered yet”, "
                + "not \(notEnteredBefore - 1).")
        }
        let usedLine = "\(Int(Self.enteredPercent))% used"
        guard await driver.waitUntil(3, { mainTexts().contains { $0.hasPrefix(usedLine) } }) else {
            return .fail("The detail does not draw “\(usedLine)” for the changed window.")
        }
        return .pass("Save entered one window at \(Int(Self.enteredPercent))%, which the detail draws as “\(usedLine)”. "
            + "“Not entered yet” now shows \(notEnteredCount()) time(s), down from \(notEnteredBefore).")
    }

    /// How many "Not entered yet" lines the window shows.
    func notEnteredCount() -> Int {
        guard let main = driver.mainWindow() else { return 0 }
        return driver.staticTexts(in: main).filter { $0 == ManualWindowNote.notEntered }.count
    }
}
#endif
