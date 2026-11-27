import SwiftUI

/// A system-styled button whose label is told how many times it was pressed, so that the label’s symbol can play its
/// motion once per press. The system keeps its own press look; only the symbol moves, and a press still runs `action`
/// at once, whatever the motion does.
struct ActivatingButton<Label: View>: View {
    let action: () -> Void
    /// The label, given the number of presses so far. A symbol's effect is triggered by a change of that number.
    @ViewBuilder let label: (Int) -> Label
    @State private var activations = 0

    var body: some View {
        Button {
            activations += 1
            action()
        } label: {
            label(activations)
        }
    }
}
