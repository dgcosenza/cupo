import SwiftUI

/// The job a symbol does in the interface. Each role has one effect, so the same action moves the same way wherever it appears.
public enum SymbolMotionRole: CaseIterable, Sendable {
    /// The refresh arrow: it turns once for each refresh request, and keeps turning while a refresh runs.
    case refresh
    /// Something added to the list.
    case add
    /// Something removed from the list.
    case remove
    /// Something edited.
    case edit
    /// A notification.
    case notify
    /// A check that passed.
    case success
    /// A check that failed.
    case failure
    /// A link that opens elsewhere.
    case openLink
    /// A status that needs the person’s attention: it pulses twice, never forever.
    case attention
}

/// The SF Symbol effect a role plays.
public enum SymbolMotionEffect: Equatable, Sendable {
    case rotate
    case bounce
    case bounceDown
    case bounceUp
    case wiggle
    case pulse
}

public extension SymbolMotionRole {
    /// The effect of the role. Every role has one, so the mapping is the single place that decides a symbol’s motion.
    var effect: SymbolMotionEffect {
        switch self {
        case .refresh: return .rotate
        case .add: return .bounce
        case .remove: return .bounceDown
        case .edit: return .wiggle
        case .notify: return .wiggle
        case .success: return .bounce
        case .failure: return .wiggle
        case .openLink: return .bounceUp
        case .attention: return .pulse
        }
    }

    /// `true` when the role’s effect keeps running while its symbol is active. Only refresh does, while a refresh runs.
    var runsWhileActive: Bool {
        self == .refresh
    }

    /// Whether a symbol with this role keeps moving at this moment: its role runs while active, it is active, and movement
    /// is allowed. A symbol that is not moving stands still, so no timer or loop runs for an idle app.
    func keepsMoving(isActive: Bool, policy: MotionPolicy) -> Bool {
        runsWhileActive && isActive && policy.allowsMovement
    }
}

public extension View {
    /// Plays the effect of `role` each time `trigger` changes. Nothing plays under Reduce Motion or `--motion off`.
    func cupoSymbolEffect<Trigger: Equatable>(_ role: SymbolMotionRole, trigger: Trigger) -> some View {
        modifier(CupoSymbolEffectModifier(role: role, trigger: trigger))
    }

    /// Runs the continuous effect of `role` while `isActive` is `true`. Only a role that `runsWhileActive` moves; the others
    /// do nothing here. Nothing plays under Reduce Motion or `--motion off`.
    func cupoSymbolActivity(_ role: SymbolMotionRole, isActive: Bool) -> some View {
        modifier(CupoSymbolActivityModifier(role: role, isActive: isActive))
    }
}

/// Applies a discrete effect, once per change of its trigger. Each effect has its own SF Symbol type, so the switch is
/// the one place that names them.
private struct CupoSymbolEffectModifier<Trigger: Equatable>: ViewModifier {
    let role: SymbolMotionRole
    let trigger: Trigger
    @Environment(\.cupoMotion) private var motion

    func body(content: Content) -> some View {
        if motion.allowsMovement {
            switch role.effect {
            case .rotate:
                content.symbolEffect(.rotate, options: .nonRepeating, value: trigger)
            case .bounce:
                content.symbolEffect(.bounce, options: .nonRepeating, value: trigger)
            case .bounceDown:
                content.symbolEffect(.bounce.down, options: .nonRepeating, value: trigger)
            case .bounceUp:
                content.symbolEffect(.bounce.up, options: .nonRepeating, value: trigger)
            case .wiggle:
                content.symbolEffect(.wiggle, options: .nonRepeating, value: trigger)
            case .pulse:
                content.symbolEffect(.pulse, options: .repeat(2), value: trigger)
            }
        } else {
            content
        }
    }
}

/// Runs a continuous effect for as long as its symbol is active. Only roles that run while active are drawn; the rest
/// stay still, so an activity flag never changes a symbol that has no activity of its own.
private struct CupoSymbolActivityModifier: ViewModifier {
    let role: SymbolMotionRole
    let isActive: Bool
    @Environment(\.cupoMotion) private var motion

    func body(content: Content) -> some View {
        // The only continuous effect in the app is the turning arrow of a refresh, so its effect is the rotation.
        content.symbolEffect(.rotate, options: .repeat(.continuous),
                             isActive: role.keepsMoving(isActive: isActive, policy: motion))
    }
}
