import AppKit
import SwiftUI

/// Applies a requested content size (`--window-size`) to the window that hosts the view. It is applied once, when the
/// view first joins a window, so the user can resize the window afterwards.
struct WindowSizeSetter: NSViewRepresentable {
    let size: CGSize?

    func makeNSView(context: Context) -> SizingView {
        let view = SizingView()
        view.requestedSize = size
        return view
    }

    func updateNSView(_ view: SizingView, context: Context) {
        view.requestedSize = size
    }

    /// An invisible view that knows the window it sits in, and sizes that window when both are known.
    final class SizingView: NSView {
        var requestedSize: CGSize? {
            didSet { applyIfPossible() }
        }
        private var hasApplied = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyIfPossible()
        }

        private func applyIfPossible() {
            guard !hasApplied, let window, let requestedSize else { return }
            hasApplied = true
            window.setContentSize(requestedSize)
        }
    }
}
