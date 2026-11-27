import Foundation

/// Where a click in the popover takes the main window. The window is then opened and the app activated by the view.
enum MenuBarDestination: Equatable {
    /// The Cupo window as it is, with its current selection.
    case window
    /// The window on one agent.
    case agent(UUID)
    /// The window with the add-agent sheet open.
    case add

    /// Sets the router so that the window shows this destination.
    @MainActor
    func apply(to router: AppRouter) {
        switch self {
        case .window:
            break
        case .agent(let id):
            router.showAgent(id)
        case .add:
            router.presentAdd()
        }
    }
}
