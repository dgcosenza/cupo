import SwiftUI

/// The style of a card or tile that acts as a button: it lifts under the pointer and sinks while it is pressed.
///
/// A style that lifts the whole card must own the card’s frame. A card whose footer sits outside its button passes
/// `lifts: false`: the button then only sinks, and its container draws the lift. The component gallery forces a state
/// through `forcedState` to show the look without a pointer.
public struct CupoCardButtonStyle: ButtonStyle {
    /// The state to draw, instead of the live one. `nil` for a live button.
    let forcedState: CupoButtonState?
    /// `false` when a container outside the button draws the lift, so only the press is drawn here.
    let lifts: Bool

    public init(forcedState: CupoButtonState? = nil, lifts: Bool = true) {
        self.forcedState = forcedState
        self.lifts = lifts
    }

    public func makeBody(configuration: Configuration) -> some View {
        CupoCardButtonBody(configuration: configuration, forcedState: forcedState, lifts: lifts)
    }
}

/// The body of `CupoCardButtonStyle`. It owns the hover state, which a `ButtonStyle` cannot hold itself.
private struct CupoCardButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let forcedState: CupoButtonState?
    let lifts: Bool
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        let state = forcedState ?? CupoButtonState.resolve(
            isHovered: isHovered,
            isPressed: configuration.isPressed,
            isEnabled: isEnabled
        )
        let look = CupoCardLook.make(state: state, allowsMovement: motion.allowsMovement)
        let animation = motion.animation(state == .pressed ? Motion.press : Motion.hover)
        Group {
            if lifts {
                configuration.label
                    .modifier(CupoCardLift(look: look))
            } else {
                // The hit area is drawn after the scale, so a pressed card keeps its full size for the pointer.
                configuration.label
                    .scaleEffect(CupoCardLook.scale(for: state, allowsMovement: motion.allowsMovement))
                    .contentShape(Rectangle())
            }
        }
        .environment(\.cupoHovered, state != .rest)
        .animation(animation, value: state)
        .onHover { isHovered = $0 }
    }
}

/// Draws the lift of a card: its scale, a larger soft shadow beneath it and a hairline highlight on its border. The card’s
/// own fill is drawn by `cupoCard`, so the shadow here sits beneath it and the content is never shadowed.
struct CupoCardLift: ViewModifier {
    let look: CupoCardLook

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
        content
            .background {
                shape
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(
                        color: Color.black.opacity(look.shadowOpacity),
                        radius: look.shadowRadius,
                        x: 0,
                        y: look.shadowOffsetY
                    )
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(look.hairlineOpacity), lineWidth: 1)
            }
            .scaleEffect(look.scale)
            // Drawn after the scale, so the hit area keeps the card’s size while the card sinks.
            .contentShape(shape)
    }
}

/// The style of an icon-only button: a rounded background fades in under the pointer, the glyph grows a little, and a press
/// shrinks the glyph and deepens the background. A disabled button is faded; a focused one keeps the system’s focus ring.
public struct CupoIconButtonStyle: ButtonStyle {
    let forcedState: CupoButtonState?

    public init(forcedState: CupoButtonState? = nil) {
        self.forcedState = forcedState
    }

    public func makeBody(configuration: Configuration) -> some View {
        CupoIconButtonBody(configuration: configuration, forcedState: forcedState)
    }
}

private struct CupoIconButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let forcedState: CupoButtonState?
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        let state = forcedState ?? CupoButtonState.resolve(
            isHovered: isHovered,
            isPressed: configuration.isPressed,
            isEnabled: isEnabled
        )
        let look = CupoIconLook.make(state: state, allowsMovement: motion.allowsMovement, isEnabled: isEnabled)
        let shape = RoundedRectangle(cornerRadius: Theme.Spacing.s, style: .continuous)
        configuration.label
            .scaleEffect(look.glyphScale)
            .opacity(look.glyphOpacity)
            .padding(Theme.Spacing.xxs)
            .background {
                shape.fill(Color.primary.opacity(look.backgroundOpacity))
            }
            .contentShape(shape)
            .environment(\.cupoHovered, state != .rest)
            .animation(motion.animation(state == .pressed ? Motion.press : Motion.hover), value: state)
            .onHover { isHovered = $0 }
    }
}

/// The style of a row that acts as a button: a rounded highlight under the pointer and a press that sinks the row. The
/// menu bar popover’s agent blocks use it.
public struct CupoRowButtonStyle: ButtonStyle {
    let forcedState: CupoButtonState?

    public init(forcedState: CupoButtonState? = nil) {
        self.forcedState = forcedState
    }

    public func makeBody(configuration: Configuration) -> some View {
        CupoRowButtonBody(configuration: configuration, forcedState: forcedState)
    }
}

private struct CupoRowButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let forcedState: CupoButtonState?
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.cupoMotion) private var motion

    var body: some View {
        let state = forcedState ?? CupoButtonState.resolve(
            isHovered: isHovered,
            isPressed: configuration.isPressed,
            isEnabled: isEnabled
        )
        let look = CupoRowLook.make(state: state, allowsMovement: motion.allowsMovement)
        let shape = RoundedRectangle(cornerRadius: Theme.insetCornerRadius, style: .continuous)
        configuration.label
            .background {
                shape.fill(.quaternary).opacity(look.highlightOpacity)
            }
            .scaleEffect(look.scale)
            // Drawn after the scale, so the hit area keeps the row’s size while the row sinks.
            .contentShape(shape)
            .environment(\.cupoHovered, state != .rest)
            .animation(motion.animation(state == .pressed ? Motion.press : Motion.hover), value: state)
            .onHover { isHovered = $0 }
    }
}
