import Foundation
import Testing
@testable import CupoUI

@Suite("Menu command availability")
struct CommandAvailabilityTests {
    private let enabledAgent = AgentFocus(id: UUID(), isEnabled: true)
    private let pausedAgent = AgentFocus(id: UUID(), isEnabled: false)

    @Test("With an enabled agent in focus and no sheet, every command is available")
    func agentFocusedNoSheet() {
        for command in AgentCommand.allCases {
            #expect(CommandAvailability.isEnabled(command, focus: enabledAgent, isSheetPresented: false))
        }
    }

    @Test("A paused agent in focus cannot be refreshed, but it can still be edited, resumed or deleted")
    func pausedAgentFocused() {
        #expect(CommandAvailability.isEnabled(.refreshSelected, focus: pausedAgent, isSheetPresented: false) == false)
        #expect(CommandAvailability.isEnabled(.edit, focus: pausedAgent, isSheetPresented: false))
        #expect(CommandAvailability.isEnabled(.toggleEnabled, focus: pausedAgent, isSheetPresented: false))
        #expect(CommandAvailability.isEnabled(.delete, focus: pausedAgent, isSheetPresented: false))
    }

    @Test("On the Overview, only Add Agent is available")
    func overviewWithoutFocus() {
        #expect(CommandAvailability.isEnabled(.addAgent, focus: nil, isSheetPresented: false))
        for command in AgentCommand.allCases where command != .addAgent {
            #expect(CommandAvailability.isEnabled(command, focus: nil, isSheetPresented: false) == false)
        }
    }

    @Test("While a sheet is open, no command is available, whichever agent is in focus")
    func sheetDisablesEveryCommand() {
        for focus in [nil, enabledAgent, pausedAgent] {
            for command in AgentCommand.allCases {
                #expect(CommandAvailability.isEnabled(command, focus: focus, isSheetPresented: true) == false)
            }
        }
    }

    @Test("Add Agent waits for an open sheet, even on the Overview, and is available again once it closes")
    func addAgentWaitsForTheSheet() {
        #expect(CommandAvailability.isEnabled(.addAgent, focus: nil, isSheetPresented: true) == false)
        #expect(CommandAvailability.isEnabled(.addAgent, focus: nil, isSheetPresented: false))
    }
}
