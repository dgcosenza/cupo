import AppKit
import SwiftUI

public extension View {
    /// Wraps the view in a card: padding, the card fill and hairline stroke, and a shadow that deepens while the pointer is over it.
    /// A card that is itself a button passes `hoverShadow: false`, because its button style already lifts it.
    func cupoCard(padding: CGFloat = Theme.cardPadding, hoverShadow: Bool = true) -> some View {
        modifier(CardModifier(padding: padding, hoverShadow: hoverShadow))
    }
}

/// The card surface. The shadow belongs to the fill alone, so the content itself is never shadowed.
private struct CardModifier: ViewModifier {
    let padding: CGFloat
    let hoverShadow: Bool
    @State private var isHovered = false
    @Environment(\.cupoMotion) private var motion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
        let deepensShadow = hoverShadow && isHovered
        let shadowRadius = deepensShadow ? Theme.cardHoverShadowRadius : Theme.cardShadowRadius
        return content
            .padding(padding)
            .background {
                shape
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(
                        color: Color.black.opacity(Theme.cardShadowOpacity),
                        radius: shadowRadius,
                        x: 0,
                        y: Theme.cardShadowOffsetY
                    )
            }
            .overlay {
                shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: Theme.cardStrokeWidth)
            }
            .animation(motion.animation(Motion.hover), value: deepensShadow)
            .onHover { isHovered = $0 }
    }
}
