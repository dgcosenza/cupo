import SwiftUI
import CupoCore

/// Maps a severity onto the system palette. Colour carries severity and nothing else in a gauge.
public enum SeverityStyle {
    /// The palette colour family of a severity.
    public enum Tone: Sendable, Equatable {
        case green
        case yellow
        case orange
        case red
    }

    /// `normal` is green, `elevated` yellow, `warning` orange; `critical` and `exhausted` are red.
    public static func tone(for severity: Severity) -> Tone {
        switch severity {
        case .normal: return .green
        case .elevated: return .yellow
        case .warning: return .orange
        case .critical, .exhausted: return .red
        }
    }

    /// The system colour of a severity.
    public static func color(for severity: Severity) -> Color {
        switch tone(for: severity) {
        case .green: return .green
        case .yellow: return .yellow
        case .orange: return .orange
        case .red: return .red
        }
    }
}
