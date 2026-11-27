import SwiftUI

/// The mark that follows Test Connection: a spinner with its caption while the test runs, then the tick or the cross that
/// ends it. The spinner and the result trade places with a scale and a fade, so the result replaces the spinner instead of
/// appearing beside it. Reduce Motion keeps only the fade.
struct ConnectionIndicator: View {
    let check: ConnectionCheck
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        ZStack {
            if check.isTesting {
                HStack(spacing: Theme.Spacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Testing…")
                        .foregroundStyle(.secondary)
                }
                .transition(swap)
            }
            if let symbol = ConnectionCheckSymbol.make(check) {
                Image(systemName: symbol.name)
                    .foregroundStyle(symbol.color)
                    .cupoSymbolEffect(symbol.role, trigger: check)
                    .transition(swap)
                    .accessibilityHidden(true)
            }
        }
        .animation(motion.animation(Motion.state), value: check)
    }

    /// The change between the two marks: a scale and a fade under motion, and a fade alone under Reduce Motion.
    private var swap: AnyTransition {
        motion.allowsMovement ? .scale(scale: 0.6).combined(with: .opacity) : .opacity
    }
}
