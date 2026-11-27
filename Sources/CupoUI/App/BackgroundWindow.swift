import AppKit
import SwiftUI

/// Places the windows of an app that runs in background mode (`--background`).
///
/// A visual check starts the app in background mode: it never activates itself, and each window it shows is ordered
/// behind the windows of other applications instead of being brought forward. The person at the Mac keeps the keyboard
/// focus and the front window, and the snapshot still captures the window, because a window behind others stays on screen.
public enum BackgroundWindow {
    /// Orders `window` behind the windows of other applications. Called for every window the app shows in background mode.
    @MainActor
    public static func placeBehind(_ window: NSWindow) {
        window.orderBack(nil)
    }

    /// Orders every window of the app that carries `title` behind the other applications. SwiftUI brings a scene
    /// forward when it is opened, so the main window is placed again after `openWindow` has run.
    @MainActor
    public static func placeBehind(titled title: String) {
        for window in NSApp.windows where window.title == title && window.isVisible {
            placeBehind(window)
        }
    }
}

/// An invisible view that places the window that hosts it, once it has joined one, when the app runs in background mode.
/// In foreground mode it does nothing, so the window behaves as before.
struct BackgroundWindowPlacer: NSViewRepresentable {
    let isBackground: Bool

    func makeNSView(context: Context) -> PlacingView {
        let view = PlacingView()
        view.isBackground = isBackground
        return view
    }

    func updateNSView(_ view: PlacingView, context: Context) {
        view.isBackground = isBackground
    }

    /// The view that knows its window and places it.
    final class PlacingView: NSView {
        var isBackground = false {
            didSet { placeIfNeeded() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            placeIfNeeded()
        }

        private func placeIfNeeded() {
            guard isBackground, let window else { return }
            BackgroundWindow.placeBehind(window)
        }
    }
}
