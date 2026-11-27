import SwiftUI

/// The arrow that shows a refresh is running. It turns continuously while a refresh runs, and once for each press of the
/// control that holds it, even when the refresh is instant. Under Reduce Motion or `--motion off` it stays still.
public struct RefreshIndicator: View {
    private let isRefreshing: Bool
    private let pressCount: Int

    /// - Parameters:
    ///   - isRefreshing: `true` while a refresh of the account, or of every account, is in flight.
    ///   - pressCount: a number that rises with each press of the control that shows the arrow; each change turns the arrow once.
    public init(isRefreshing: Bool, pressCount: Int = 0) {
        self.isRefreshing = isRefreshing
        self.pressCount = pressCount
    }

    public var body: some View {
        Image(systemName: "arrow.clockwise")
            .font(.caption)
            .foregroundStyle(.secondary)
            .cupoSymbolEffect(.refresh, trigger: pressCount)
            .cupoSymbolActivity(.refresh, isActive: isRefreshing)
            .accessibilityLabel("Refreshing")
            .accessibilityHidden(!isRefreshing)
    }
}
