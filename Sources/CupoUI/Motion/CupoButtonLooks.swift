import SwiftUI

/// The state a Cupo button is drawn in. A live button derives it from the pointer and the press; the component gallery
/// forces one so that every look can be photographed without a pointer.
public enum CupoButtonState: Equatable, Sendable {
    case rest
    case hovered
    case pressed

    /// The state of a live button. A press wins over hover, and a disabled button shows neither.
    public static func resolve(isHovered: Bool, isPressed: Bool, isEnabled: Bool) -> CupoButtonState {
        guard isEnabled else { return .rest }
        if isPressed { return .pressed }
        return isHovered ? .hovered : .rest
    }
}

/// The look of a card that acts as a button: its scale, its soft shadow and its hairline highlight. The rules are pure, so
/// they are tested without drawing. Under Reduce Motion the scale and the shadow stay at rest, and only the highlight,
/// which is opacity, changes.
public struct CupoCardLook: Equatable, Sendable {
    public let scale: Double
    public let shadowOpacity: Double
    public let shadowRadius: Double
    public let shadowOffsetY: Double
    public let hairlineOpacity: Double

    /// The look of a card in `state`, where `allowsMovement` is `false` under Reduce Motion or `--motion off`.
    public static func make(state: CupoButtonState, allowsMovement: Bool) -> CupoCardLook {
        let lifted = state == .hovered && allowsMovement
        return CupoCardLook(
            scale: scale(for: state, allowsMovement: allowsMovement),
            shadowOpacity: lifted ? 0.12 : 0,
            shadowRadius: lifted ? 14 : 0,
            shadowOffsetY: lifted ? 6 : 0,
            hairlineOpacity: state == .rest ? 0 : 0.14
        )
    }

    /// The scale of a card: a lift under the pointer, a sink while pressed, and none when movement is not allowed.
    public static func scale(for state: CupoButtonState, allowsMovement: Bool) -> Double {
        guard allowsMovement else { return 1 }
        switch state {
        case .rest: return 1
        case .hovered: return 1.012
        case .pressed: return 0.985
        }
    }
}

/// The look of an icon-only button: the glyph’s scale and opacity, and the rounded background behind it.
public struct CupoIconLook: Equatable, Sendable {
    public let glyphScale: Double
    public let glyphOpacity: Double
    public let backgroundOpacity: Double

    /// The look of an icon button in `state`. A disabled button is drawn at rest and faded, like the system’s own.
    public static func make(state requested: CupoButtonState, allowsMovement: Bool, isEnabled: Bool) -> CupoIconLook {
        // A disabled button is drawn at rest, whatever state it is asked for.
        let state: CupoButtonState = isEnabled ? requested : .rest
        let glyphScale: Double
        let backgroundOpacity: Double
        switch state {
        case .rest:
            glyphScale = 1
            backgroundOpacity = 0
        case .hovered:
            glyphScale = allowsMovement ? 1.08 : 1
            backgroundOpacity = 0.10
        case .pressed:
            glyphScale = allowsMovement ? 0.90 : 1
            backgroundOpacity = 0.16
        }
        return CupoIconLook(
            glyphScale: glyphScale,
            glyphOpacity: isEnabled ? 1 : Theme.disabledControlOpacity,
            backgroundOpacity: backgroundOpacity
        )
    }
}

/// The look of a row that acts as a button, as the menu bar popover lists its agents: a rounded highlight and a press.
public struct CupoRowLook: Equatable, Sendable {
    public let scale: Double
    public let highlightOpacity: Double

    /// The look of a row in `state`. The highlight is opacity, so it appears under Reduce Motion as well.
    public static func make(state: CupoButtonState, allowsMovement: Bool) -> CupoRowLook {
        switch state {
        case .rest:
            return CupoRowLook(scale: 1, highlightOpacity: 0)
        case .hovered:
            return CupoRowLook(scale: 1, highlightOpacity: 1)
        case .pressed:
            return CupoRowLook(scale: allowsMovement ? 0.985 : 1, highlightOpacity: 1)
        }
    }
}

/// The hover state a button reports to the views it contains, so that an icon inside a hovered card or row can answer it.
private struct CupoHoveredKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// `true` while the control that contains this view is hovered or pressed. A provider icon scales with it.
    var cupoHovered: Bool {
        get { self[CupoHoveredKey.self] }
        set { self[CupoHoveredKey.self] = newValue }
    }
}
