import SwiftUI

/// The line that stands in for the readings of a paused agent that has never been read. A paused agent is not read, so
/// its card and its detail say why they are empty.
struct PausedAgentNote: View {
    var body: some View {
        Text("Paused. Turn tracking back on to read this agent.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
