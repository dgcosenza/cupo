import SwiftUI
import CupoUI

/// Opens the main window once the menu bar item has appeared. SwiftUI does not always open a `Window` scene at launch
/// (observed for some launch arguments, such as `--demo --show overview`), so the app asks for it explicitly. The
/// window is single-instance, so when SwiftUI has already opened it this only brings it forward.
struct MainWindowOpener: View {
    /// `true` for `--background`: the window is ordered back again once SwiftUI has brought it forward.
    let isBackground: Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                openWindow(id: "main")
                if isBackground {
                    // The window is created on the next pass of the run loop, so it is placed once it exists.
                    DispatchQueue.main.async {
                        BackgroundWindow.placeBehind(titled: "Cupo")
                    }
                }
            }
    }
}
