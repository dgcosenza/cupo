import SwiftUI
import CupoCore

/// Where a window’s token figures appear. The cards, their rows and the detail show them beneath the reset lines; the
/// menu bar popover is too narrow for them and leaves them out.
enum WindowTokenLine {
    /// The token figures to draw beside `presentation`, or `nil` when the surface does not show figures or the window has
    /// none. A disabled window and one never entered carry no figures, so they never reach this point with text.
    static func text(for presentation: WindowPresentation, showsTokens: Bool) -> String? {
        guard showsTokens else { return nil }
        return presentation.tokenLine
    }

    /// The sentence VoiceOver reads for a window: its own sentence, followed by its token figures when a surface shows them.
    static func spokenLabel(for presentation: WindowPresentation, showsTokens: Bool) -> String {
        guard let tokens = text(for: presentation, showsTokens: showsTokens) else {
            return presentation.accessibilityLabel
        }
        return [presentation.accessibilityLabel, tokens].joined(separator: " ")
    }
}

/// The token figures of a window as one caption line in the secondary colour. It wraps rather than being cut off.
struct WindowTokenLineView: View {
    let text: String

    var body: some View {
        Text(LocalizedStringKey(text))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
