import Foundation
import CupoCore

/// Fixed sample data for the gallery. Reset times are placed relative to the moment the gallery is drawn.
enum GallerySamples {
    /// The usage levels that rings and bars are drawn at.
    static let usageLevels: [Double] = [0, 0.25, 0.6, 0.8, 0.9, 0.97, 1]

    /// The whole-number percentage of a level, such as "25%".
    static func percentLabel(_ level: Double) -> String {
        "\(Int((level * 100).rounded()))%"
    }

    /// A sample window. Its reset is `resetIn` seconds after `now`, or unknown when `resetIn` is `nil`.
    static func window(
        id: String = "five_hour",
        title: String = "5-hour window",
        kind: WindowKind = .fiveHour,
        group: String? = nil,
        used: Double,
        resetIn: TimeInterval? = 7_800,
        duration: TimeInterval = 18_000,
        disabled: Bool = false,
        note: String? = nil,
        reading: ReadingState = .current,
        now: Date
    ) -> QuotaWindow {
        QuotaWindow(
            id: id,
            kind: kind,
            title: title,
            group: group,
            usedFraction: used,
            resetsAt: resetIn.map { now.addingTimeInterval($0) },
            duration: duration,
            isDisabled: disabled,
            note: note,
            reading: reading
        )
    }

    /// Accounts whose icons are overridden: one with a symbol and tint, one with a tint only, one whose symbol does not exist.
    static let symbolAccount = AgentAccount(name: "Codex", provider: .codex, symbolName: "bolt.fill", tintHex: "#FF9F0A")
    static let tintAccount = AgentAccount(name: "Grok Build", provider: .grokBuild, tintHex: "#0A84FF")
    static let missingSymbolAccount = AgentAccount(name: "Claude Code", provider: .claudeCode, symbolName: "not.a.real.symbol")
    /// A hand-maintained agent, whose card offers Update Usage in its footer.
    static let handMaintainedAccount = AgentAccount(name: "Custom Agent", provider: .manual)
}
