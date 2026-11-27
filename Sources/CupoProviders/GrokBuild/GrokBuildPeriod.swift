import Foundation
import CupoCore

/// How a billing period becomes a window: which standard window it is, or a custom one when it fits none.
enum GrokBuildPeriod {
    /// The identity of the window a billing period produces.
    struct Descriptor: Equatable {
        var id: String
        var kind: WindowKind
        var title: String
        /// The standard window’s length, used when the period’s own length is unknown. `nil` for a custom window.
        var nominalDuration: TimeInterval?
    }

    private static let weekly = standard(.weekly)
    private static let monthly = standard(.monthly)
    private static let daily = standard(.daily)
    private static let custom = Descriptor(id: "period", kind: .custom, title: String(localized: "Billing period"), nominalDuration: nil)

    /// The descriptor of a standard window: its identity, and its standard length when the period’s own is unknown.
    private static func standard(_ window: StandardWindow) -> Descriptor {
        Descriptor(id: window.id, kind: window.kind, title: window.title, nominalDuration: window.duration)
    }

    /// The descriptor of a period. The declared type decides first; a period of an unknown type is classified by its measured length.
    static func descriptor(type: String?, measured: TimeInterval?) -> Descriptor {
        let name = (type ?? "").uppercased()
        if name.contains("WEEKLY") { return weekly }
        if name.contains("MONTHLY") { return monthly }
        if name.contains("DAILY") { return daily }
        if let measured {
            let days = measured / 86_400
            if days >= 6 && days <= 8 { return weekly }
            if days >= 27 && days <= 32 { return monthly }
        }
        return custom
    }

    /// The window’s duration: the measured length when the period has one, otherwise the standard length.
    static func duration(of descriptor: Descriptor, measured: TimeInterval?) -> TimeInterval? {
        measured ?? descriptor.nominalDuration
    }

    /// The length from `start` to `end`. `nil` unless both are known and the end is after the start.
    static func measuredLength(start: Date?, end: Date?) -> TimeInterval? {
        guard let start, let end else { return nil }
        let length = end.timeIntervalSince(start)
        return length > 0 ? length : nil
    }
}
