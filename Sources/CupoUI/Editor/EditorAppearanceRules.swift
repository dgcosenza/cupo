import Foundation
import CupoCore

/// One SF Symbol offered by the icon picker.
struct EditorSymbol: Hashable, Identifiable {
    /// The SF Symbol name.
    let name: String
    /// The English name of the symbol, for tooltips and VoiceOver.
    let title: String

    var id: String { name }
}

/// The curated symbols of the icon picker: tools, documents and ideas that suit AI agents.
enum EditorSymbols {
    /// Twenty-four symbols, in the order the grid shows them.
    static let all: [EditorSymbol] = [
        EditorSymbol(name: "sparkles", title: "Sparkles"),
        EditorSymbol(name: "brain", title: "Brain"),
        EditorSymbol(name: "wand.and.stars", title: "Wand"),
        EditorSymbol(name: "bolt.fill", title: "Bolt"),
        EditorSymbol(name: "cpu.fill", title: "Processor"),
        EditorSymbol(name: "terminal.fill", title: "Terminal"),
        EditorSymbol(name: "chevron.left.forwardslash.chevron.right", title: "Code"),
        EditorSymbol(name: "curlybraces", title: "Braces"),
        EditorSymbol(name: "hammer.fill", title: "Hammer"),
        EditorSymbol(name: "wrench.and.screwdriver.fill", title: "Tools"),
        EditorSymbol(name: "gearshape.fill", title: "Gear"),
        EditorSymbol(name: "puzzlepiece.fill", title: "Puzzle piece"),
        EditorSymbol(name: "cube.fill", title: "Cube"),
        EditorSymbol(name: "shippingbox.fill", title: "Package"),
        EditorSymbol(name: "server.rack", title: "Server"),
        EditorSymbol(name: "network", title: "Network"),
        EditorSymbol(name: "bubble.left.and.bubble.right.fill", title: "Conversation"),
        EditorSymbol(name: "doc.text.fill", title: "Document"),
        EditorSymbol(name: "waveform", title: "Waveform"),
        EditorSymbol(name: "eye.fill", title: "Eye"),
        EditorSymbol(name: "lightbulb.fill", title: "Idea"),
        EditorSymbol(name: "chart.bar.fill", title: "Chart"),
        EditorSymbol(name: "cloud.fill", title: "Cloud"),
        EditorSymbol(name: "paperplane.fill", title: "Paper plane"),
    ]

    /// The symbols split into rows of `columns`; only the last row may be shorter.
    static func rows(columns: Int) -> [[EditorSymbol]] {
        guard columns > 0 else { return [] }
        return stride(from: 0, to: all.count, by: columns).map { start in
            Array(all[start..<min(start + columns, all.count)])
        }
    }
}

/// A tint offered by the editor, as `#RRGGBB`.
struct EditorTint: Hashable, Identifiable {
    /// The English colour name, for tooltips and VoiceOver.
    let title: String
    let hex: String

    var id: String { hex }
}

/// The tint swatches. The provider’s own colour comes first and is represented by `nil`; the nine presets follow.
enum EditorTints {
    /// Nine colours of the system palette, in the order the swatches show them.
    static let presets: [EditorTint] = [
        EditorTint(title: "Red", hex: "#FF3B30"),
        EditorTint(title: "Orange", hex: "#FF9500"),
        EditorTint(title: "Yellow", hex: "#FFCC00"),
        EditorTint(title: "Green", hex: "#34C759"),
        EditorTint(title: "Teal", hex: "#30B0C7"),
        EditorTint(title: "Blue", hex: "#007AFF"),
        EditorTint(title: "Indigo", hex: "#5856D6"),
        EditorTint(title: "Purple", hex: "#AF52DE"),
        EditorTint(title: "Pink", hex: "#FF2D55"),
    ]

    /// Writes a swatch into the account: the provider default (`nil`) clears the override, a preset sets its hex.
    static func apply(_ choice: EditorTint?, to account: inout AgentAccount) {
        account.tintHex = choice?.hex
    }

    /// `true` when the swatch is the one in use: the default when the account has no tint, otherwise the matching preset.
    static func isSelected(_ choice: EditorTint?, tintHex: String?) -> Bool {
        guard let choice else { return tintHex == nil }
        return tintHex?.uppercased() == choice.hex
    }
}

/// Whether an agent’s icon is drawn from the app or the provider (`app`), or is an SF Symbol the user picked (`symbol`).
enum EditorIconSource: Equatable {
    case app
    case symbol

    /// `symbol` when the account names a non-blank symbol, otherwise `app`.
    static func make(symbolName: String?) -> EditorIconSource {
        let name = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? .app : .symbol
    }

    /// Writes this source into the account. `app` clears the symbol; `symbol` keeps the one in use or takes the first curated one.
    func apply(to account: inout AgentAccount) {
        switch self {
        case .app:
            account.symbolName = nil
        case .symbol:
            if EditorIconSource.make(symbolName: account.symbolName) == .app {
                account.symbolName = EditorSymbols.all.first?.name
            }
        }
    }
}
