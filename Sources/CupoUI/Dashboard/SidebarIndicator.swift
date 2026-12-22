import SwiftUI
import CupoCore

/// What a sidebar row shows at its trailing edge, decided from the agent’s state: paused, a status problem, the gauge of
/// the most constrained window, or nothing yet.
enum SidebarIndicator: Equatable {
    /// A paused agent: a pause symbol.
    case paused
    /// A status other than ok: the symbol that `StatusPresentation` names for it.
    case status(symbol: String, needsAttention: Bool, spoken: String)
    /// The most constrained window’s gauge, drawn as a small ring in the user’s display mode and severity colour, with
    /// the sentence VoiceOver reads for that window.
    case ring(usedFraction: Double, gaugeFraction: Double, mode: UsageDisplayMode, spoken: String)
    /// No status problem and no window yet.
    case none

    /// The indicator for an agent at `now`. The ring describes `mostConstrained` as the window reads at `now`, in `mode`
    /// and `locale`, so that the sentence for speech matches the card.
    static func make(isEnabled: Bool, status: SnapshotStatus?, mostConstrained: QuotaWindow?,
                     mode: UsageDisplayMode, locale: Locale, now: Date) -> SidebarIndicator {
        guard isEnabled else { return .paused }
        if let status, let symbol = StatusPresentation.symbolName(for: status) {
            return .status(
                symbol: symbol,
                needsAttention: StatusPresentation.isAttention(status),
                spoken: spokenStatus(status)
            )
        }
        guard let mostConstrained else { return .none }
        let presentation = WindowPresentation(window: mostConstrained, mode: mode, locale: locale, now: now)
        return .ring(
            usedFraction: presentation.usedFraction,
            gaugeFraction: presentation.gaugeFraction,
            mode: mode,
            spoken: presentation.accessibilityLabel
        )
    }

    /// Whether the indicator is drawn on its chip at all. A row with nothing to say keeps its trailing space empty.
    var drawsChip: Bool {
        if case .none = self { return false }
        return true
    }

    /// What VoiceOver says for the indicator: the pause, the status problem, or the window the ring shows.
    var spokenText: String? {
        switch self {
        case .paused:
            return String(localized: "Paused")
        case .status(_, _, let spoken):
            return spoken
        case .ring(_, _, _, let spoken):
            return spoken
        case .none:
            return nil
        }
    }

    /// The short description of a status problem, for speech.
    private static func spokenStatus(_ status: SnapshotStatus) -> String {
        switch status {
        case .ok:
            return ""
        case .needsAuthentication:
            return String(localized: "Needs sign-in")
        case .unavailable:
            return String(localized: "Unavailable")
        case .failed(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? String(localized: "Could not update") : trimmed
        }
    }
}

/// The drawn form of a `SidebarIndicator`. It sits on an opaque chip in the window’s content colour, so its contrast does
/// not depend on the row’s highlight: on a selected row the accent colour would otherwise wash out the severity colours.
struct SidebarIndicatorView: View {
    let indicator: SidebarIndicator
    @Environment(\.cupoMotion) private var motion

    /// The size of the indicator inside its chip.
    private static let glyphSize: CGFloat = 16
    /// The chip’s size: the height of the row’s icon, so the indicator never changes the row’s height.
    private static let chipSize: CGFloat = 20

    var body: some View {
        ZStack {
            if indicator.drawsChip {
                Circle()
                    .fill(Color(nsColor: .controlBackgroundColor))
            }
            glyph
                .frame(width: Self.glyphSize, height: Self.glyphSize)
        }
        .frame(width: Self.chipSize, height: Self.chipSize)
        .animation(motion.animation(Motion.state), value: indicator)
    }

    /// The glyph. A paused or status badge appears and disappears with a symbol transition, and a change between two status
    /// symbols replaces the one symbol with the other.
    @ViewBuilder
    private var glyph: some View {
        switch indicator {
        case .paused:
            Image(systemName: "pause.circle")
                .foregroundStyle(.secondary)
                .transition(.symbolEffect(.automatic))
        case .status(let symbol, let needsAttention, _):
            Image(systemName: symbol)
                .foregroundStyle(needsAttention ? Color.orange : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
                .transition(.symbolEffect(.automatic))
        case .ring(let usedFraction, let gaugeFraction, let mode, _):
            UsageRing(
                usedFraction: gaugeFraction,
                lineWidth: 3,
                gaugeColor: SeverityStyle.color(for: Severity(usedFraction: usedFraction)),
                trackColor: mode == .remaining && usedFraction >= 1 ? .red : nil
            )
        case .none:
            Color.clear
        }
    }
}
