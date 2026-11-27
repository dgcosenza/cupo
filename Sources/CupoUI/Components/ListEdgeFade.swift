import SwiftUI

extension View {
    /// Fades the top and bottom edges of a scrolling list that have rows beyond them, so a row cut by the edge reads as
    /// continuing rather than as a rendering fault. An edge with nothing beyond it stays solid.
    func listEdgeFade(_ edges: MenuBarListEdges) -> some View {
        mask { ListEdgeFadeMask(edges: edges) }
    }
}

/// The mask for `listEdgeFade`: opaque in the middle, fading over each edge that has rows beyond it. Only alpha matters.
private struct ListEdgeFadeMask: View {
    let edges: MenuBarListEdges

    var body: some View {
        let fade: CGFloat = 12
        VStack(spacing: 0) {
            LinearGradient(
                colors: [edges.hasRowsAbove ? .clear : .primary, .primary],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: fade)
            Rectangle()
                .fill(.primary)
            LinearGradient(
                colors: [.primary, edges.hasRowsBelow ? .clear : .primary],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: fade)
        }
    }
}
