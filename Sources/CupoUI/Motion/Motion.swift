import SwiftUI

/// The motion tokens of the interface. Every animation in Cupo is one of these, so the app keeps one rhythm: quick,
/// springy and small, and always in answer to something a person did or a value that changed. Nothing loops for decoration.
public enum Motion {
    /// A press: the quick spring of a control that sinks under the pointer and comes back.
    public static let press: Animation = .spring(response: 0.22, dampingFraction: 0.70)
    /// A hover: a short ease that lifts or highlights a control as the pointer enters or leaves it.
    public static let hover: Animation = .easeOut(duration: 0.16)
    /// A state change, such as a card that appears or a banner that changes.
    public static let state: Animation = .spring(response: 0.38, dampingFraction: 0.82)
    /// A gauge: a slower spring, so that a ring settles on its new value instead of snapping to it.
    public static let gauge: Animation = .spring(response: 0.70, dampingFraction: 0.86)
    /// Something that fades or slides in for the first time.
    public static let appear: Animation = .easeOut(duration: 0.28)
    /// The fade that replaces every other motion under Reduce Motion. Callers then change opacity only.
    public static let reducedFade: Animation = .easeOut(duration: 0.12)

    /// The delay, in seconds, before the item at `index` starts its entrance: 35 ms per item, with the ninth and later
    /// items starting together, so a long list does not finish long after its first row.
    public static func stagger(index: Int) -> TimeInterval {
        Double(max(0, min(index, 8))) * 0.035
    }

    /// The animation a change should run with, or `nil` when it should happen at once.
    ///
    /// - Parameters:
    ///   - animation: the token for the change when motion is allowed.
    ///   - reduceMotion: the Reduce Motion setting of the system.
    ///   - enabled: `false` under `--motion off`, which shows every view in its final state.
    /// - Returns: `nil` when motion is disabled; the reduced fade under Reduce Motion, where callers may change opacity
    ///   only; and `animation` otherwise.
    public static func resolved(_ animation: Animation, reduceMotion: Bool, enabled: Bool) -> Animation? {
        guard enabled else { return nil }
        return reduceMotion ? reducedFade : animation
    }
}

/// The motion settings of one view, read from the environment: whether the system asks for less motion, and whether
/// the app allows motion at all. Every custom animation asks this policy, so Reduce Motion and `--motion off` are honoured
/// in one place.
public struct MotionPolicy: Equatable, Sendable {
    /// `true` when the system’s Reduce Motion setting is on.
    public var reduceMotion: Bool
    /// `false` under `--motion off`.
    public var isEnabled: Bool

    public init(reduceMotion: Bool, isEnabled: Bool) {
        self.reduceMotion = reduceMotion
        self.isEnabled = isEnabled
    }

    /// The animation for a change that may also fade, as `Motion.resolved` decides it: under Reduce Motion it is the short fade.
    public func animation(_ animation: Animation) -> Animation? {
        Motion.resolved(animation, reduceMotion: reduceMotion, enabled: isEnabled)
    }

    /// `true` when an element may move, scale or rotate. Reduce Motion and `--motion off` both forbid it; opacity may still change.
    public var allowsMovement: Bool {
        isEnabled && !reduceMotion
    }

    /// The animation for a change of position, size or rotation: the animation itself when movement is allowed, and `nil`
    /// otherwise. A change of opacity alone uses `animation(_:)`, which keeps a short fade under Reduce Motion.
    public func movement(_ animation: Animation) -> Animation? {
        allowsMovement ? animation : nil
    }
}

/// `false` when motion is turned off with `--motion off`. Plain `EnvironmentKey`, because the `@Entry` macro does not
/// compile with this toolchain.
private struct CupoMotionEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

public extension EnvironmentValues {
    /// Whether the app allows motion. The app sets it from `--motion`; snapshots and tests use `false` for a settled frame.
    var cupoMotionEnabled: Bool {
        get { self[CupoMotionEnabledKey.self] }
        set { self[CupoMotionEnabledKey.self] = newValue }
    }

    /// The motion policy of this view: the system’s Reduce Motion together with the app’s motion switch.
    var cupoMotion: MotionPolicy {
        MotionPolicy(reduceMotion: accessibilityReduceMotion, isEnabled: cupoMotionEnabled)
    }
}
