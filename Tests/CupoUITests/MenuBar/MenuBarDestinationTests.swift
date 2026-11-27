import Foundation
import Testing
@testable import CupoUI

@MainActor
@Suite("Menu bar destinations")
struct MenuBarDestinationTests {
    @Test("A click on an agent selects that agent in the main window")
    func agent() {
        let router = AppRouter()
        let id = UUID()
        MenuBarDestination.agent(id).apply(to: router)
        #expect(router.selection == .agent(id))
        #expect(router.editor == nil)
    }

    @Test("Add Agent opens the add sheet and leaves the selection alone")
    func add() {
        let router = AppRouter()
        MenuBarDestination.add.apply(to: router)
        #expect(router.editor == .add)
        #expect(router.selection == .overview)
    }

    @Test("Open Cupo keeps the main window’s selection as it is")
    func window() {
        let router = AppRouter()
        let id = UUID()
        router.showAgent(id)
        MenuBarDestination.window.apply(to: router)
        #expect(router.selection == .agent(id))
        #expect(router.editor == nil)
    }
}
