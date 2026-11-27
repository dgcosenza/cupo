#if DEBUG
import Foundation
import CupoCore

/// Steps 6 to 8: the agent is duplicated, paused and resumed, and then both copies are deleted through the confirmation.
/// Each step first checks whether an earlier attempt already made its change, so a retry after a disturbed attempt repeats
/// no action that took effect (see `SelfTestScenario.record`).
extension SelfTestScenario {
    /// Duplicate, from the Agent menu, adds a copy named after the agent, and both agents have a row on screen.
    func duplicateAgent() async -> SelfTestOutcome {
        guard let id = agentID, let original = model.account(id: id) else {
            return .fail("No agent was added in step 2.")
        }
        let copyName = "\(original.name) copy"
        // A retried attempt reuses the copy an earlier attempt made, so the step never duplicates a second time.
        if copyID == nil, let existing = model.accounts.first(where: { $0.name == copyName }) {
            copyID = existing.id
        }
        if copyID == nil {
            let before = model.accounts.count
            guard await driver.chooseCommand("Duplicate", in: "Agent", until: { model.accounts.count == before + 1 }) else {
                return .fail("Duplicate in the Agent menu did not add an agent to the model.")
            }
            guard let copy = model.accounts.first(where: { $0.name == copyName }) else {
                return .fail("The copy is not named “\(copyName)”.")
            }
            copyID = copy.id
        }
        guard let copy = copyID.flatMap({ model.account(id: $0) }) else {
            return .fail("The copy is not in the model.")
        }
        let rows = await driver.waitUntil(3) {
            sidebarRowNames(id, original.name) && sidebarRowNames(copy.id, copy.name)
        }
        guard rows else {
            return .fail("The sidebar does not show a row that names each of “\(original.name)” and “\(copy.name)”.")
        }
        return .pass("Two rows are on screen, named “\(original.name)” and “\(copy.name)”.")
    }

    /// Disable pauses the agent in focus, and its detail then reads "Paused". Enable resumes it, and the note goes. A change
    /// that an earlier attempt already made is not made again.
    func pauseAndResume() async -> SelfTestOutcome {
        guard let id = agentID else {
            return .fail("No agent was added in step 2.")
        }
        if model.account(id: id)?.isEnabled == true {
            guard await driver.chooseCommand("Disable", in: "Agent", until: { model.account(id: id)?.isEnabled == false }) else {
                return .fail("Disable in the Agent menu did not pause the agent in the model.")
            }
        }
        guard await driver.waitUntil(3, { mainTexts().contains("Paused") }) else {
            return .fail("The detail does not read “Paused” after Disable.")
        }
        if model.account(id: id)?.isEnabled == false {
            guard await driver.chooseCommand("Enable", in: "Agent", until: { model.account(id: id)?.isEnabled == true }) else {
                return .fail("Enable in the Agent menu did not resume the agent in the model.")
            }
        }
        guard await driver.waitUntil(3, { !mainTexts().contains("Paused") }) else {
            return .fail("The detail still reads “Paused” after Enable.")
        }
        return .pass("Disable paused the agent, and its detail read “Paused”. Enable resumed it.")
    }

    /// Delete asks first. Cancel closes the confirmation and keeps both agents. Delete then removes the agent, and then its
    /// copy, which is selected from the sidebar first. A deletion that an earlier attempt made is not made again.
    func cancelThenDelete() async -> SelfTestOutcome {
        guard let id = agentID, let copy = copyID else {
            return .fail("Steps 2 and 6 did not leave two agents to delete.")
        }
        if model.account(id: id) != nil, model.account(id: copy) != nil {
            if let failure = await checkCancelKeepsAgents(id: id, copy: copy) {
                return failure
            }
        }
        if model.account(id: id) != nil {
            guard await openDeleteConfirmation(), let confirm = driver.element(AccessibilityID.confirmDelete) else {
                return .fail("Delete… did not ask for confirmation the second time.")
            }
            guard await driver.press(confirm, until: { model.account(id: id) == nil }) else {
                return .fail("Delete did not remove the agent from the model.")
            }
        }
        if model.account(id: copy) != nil {
            guard let copyRow = driver.element(AccessibilityID.agentRow(copy)),
                  await driver.select(copyRow, until: { router.selection == .agent(copy) }) else {
                return .fail("The copy could not be selected in the sidebar.")
            }
            guard await openDeleteConfirmation(), let copyConfirm = driver.element(AccessibilityID.confirmDelete) else {
                return .fail("Delete… did not ask for confirmation for the copy.")
            }
            guard await driver.press(copyConfirm, until: { model.account(id: copy) == nil }) else {
                return .fail("Delete did not remove the copy from the model.")
            }
        }
        let rowsGone = await driver.waitUntil(3) {
            driver.element(AccessibilityID.agentRow(id)) == nil && driver.element(AccessibilityID.agentRow(copy)) == nil
        }
        guard rowsGone else {
            return .fail("The sidebar still shows a row for a deleted agent.")
        }
        return .pass("Cancel kept both agents. Delete removed the agent and then its copy, and their sidebar rows are gone.")
    }

    /// Cancel closes the confirmation and keeps both agents and their sidebar rows. Returns the failure, or `nil` when it does.
    private func checkCancelKeepsAgents(id: UUID, copy: UUID) async -> SelfTestOutcome? {
        guard await openDeleteConfirmation() else {
            return SelfTestOutcome.fail("Delete… did not ask for confirmation.")
        }
        guard let cancel = driver.element(AccessibilityID.cancelDelete) else {
            return SelfTestOutcome.fail("The Cancel button of the confirmation is not on screen.")
        }
        guard await driver.press(cancel, until: { driver.element(AccessibilityID.cancelDelete) == nil }) else {
            return SelfTestOutcome.fail("Cancel did not close the confirmation.")
        }
        guard model.account(id: id) != nil, model.account(id: copy) != nil else {
            return SelfTestOutcome.fail("Cancel removed an agent from the model.")
        }
        let rowsKept = await driver.waitUntil(3) {
            driver.element(AccessibilityID.agentRow(id)) != nil && driver.element(AccessibilityID.agentRow(copy)) != nil
        }
        return rowsKept ? nil : SelfTestOutcome.fail("Cancel removed a sidebar row.")
    }

    /// Chooses Delete… from the Agent menu and waits for the confirmation to appear.
    private func openDeleteConfirmation() async -> Bool {
        await driver.chooseCommand("Delete…", in: "Agent", until: { driver.element(AccessibilityID.confirmDelete) != nil })
    }

    /// The static text of the main window, in order.
    func mainTexts() -> [String] {
        guard let main = driver.mainWindow() else { return [] }
        return driver.staticTexts(in: main)
    }
}
#endif
