import SwiftUI

/// The symbol that ends a Test Connection: a green tick when the sign-in worked and windows were found, an orange cross when
/// the test failed, and nothing when it has not finished or reported no windows. A spinner runs while it is testing.
struct ConnectionCheckSymbol: Equatable {
    /// The SF Symbol name.
    let name: String
    /// The symbol’s colour.
    let color: Color
    /// The motion the symbol plays when the test finishes.
    let role: SymbolMotionRole

    static func == (lhs: ConnectionCheckSymbol, rhs: ConnectionCheckSymbol) -> Bool {
        lhs.name == rhs.name && lhs.role == rhs.role
    }

    /// The symbol for a check, or `nil` while it runs, before it starts, or when it reported no windows.
    static func make(_ check: ConnectionCheck) -> ConnectionCheckSymbol? {
        guard case .finished(let outcome) = check else { return nil }
        switch outcome {
        case .windows:
            return ConnectionCheckSymbol(name: "checkmark.circle.fill", color: .green, role: .success)
        case .failed:
            return ConnectionCheckSymbol(name: "xmark.circle.fill", color: .orange, role: .failure)
        case .noWindows:
            return nil
        }
    }
}
