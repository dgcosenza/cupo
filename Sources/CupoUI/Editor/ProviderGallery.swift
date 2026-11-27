import SwiftUI
import CupoCore

/// The order of the gallery: the built-in agents in catalog order, split into rows of two.
enum ProviderGalleryLayout {
    /// Every built-in agent in catalog order; the custom agent is left out.
    static var builtInKinds: [ProviderKind] {
        ProviderCatalog.all.map(\.kind).filter { $0 != .manual }
    }

    /// `items` split into rows of two; the last row holds one item when the count is odd.
    static func rows<Item>(of items: [Item]) -> [[Item]] {
        stride(from: 0, to: items.count, by: 2).map { start in
            Array(items[start..<min(start + 2, items.count)])
        }
    }
}

/// The first screen of "Add Agent": a search field, then the agents in three groups. The agents Cupo reads automatically
/// carry a badge that says whether each was found on this Mac; the templates and the custom agent carry none.
struct ProviderGallery: View {
    /// Called with the tile the user chose.
    let onChoose: (GalleryChoice) -> Void
    @Environment(AppModel.self) private var model
    /// The detection results, or `nil` while the check is running.
    @State private var detections: [ProviderKind: DetectionResult]?
    /// What the user typed in the search field.
    @State private var query = ""

    var body: some View {
        let content = GalleryContent.make(query: query)
        VStack(spacing: Theme.Spacing.s) {
            GallerySearchField(query: $query)
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.top, Theme.Spacing.m)
            if content.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                        groups(content)
                    }
                    .padding(Theme.Spacing.l)
                }
            }
        }
        .task {
            detections = await model.detectAll()
        }
    }

    /// The groups that have a tile to show, in gallery order. A group with no match is left out with its heading.
    @ViewBuilder
    private func groups(_ content: GalleryContent) -> some View {
        if !content.readAutomatically.isEmpty {
            section(.readAutomatically) {
                tileGrid(content.readAutomatically) { kind in
                    ProviderTile(
                        kind: kind,
                        badge: DetectionBadge.make(detections: detections, kind: kind),
                        onChoose: onChoose
                    )
                }
            }
        }
        if !content.trackedByHand.isEmpty {
            section(.trackedByHand) {
                tileGrid(content.trackedByHand) { template in
                    TemplateTile(template: template, onChoose: onChoose)
                }
            }
        }
        if content.showsCustom {
            section(.custom) {
                tileGrid([ProviderKind.manual]) { kind in
                    ProviderTile(kind: kind, badge: nil, onChoose: onChoose)
                }
            }
        }
    }

    /// A group’s heading and its tiles.
    private func section<Body: View>(_ category: GalleryCategory, @ViewBuilder body: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(category.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            body()
        }
    }

    /// The tiles in rows of two. A tile left alone in its row spans the row, as the custom agent does.
    private func tileGrid<Item: Identifiable, Tile: View>(
        _ items: [Item],
        @ViewBuilder tile: @escaping (Item) -> Tile
    ) -> some View {
        Grid(horizontalSpacing: Theme.Spacing.s, verticalSpacing: Theme.Spacing.s) {
            ForEach(Array(ProviderGalleryLayout.rows(of: items).enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(row) { item in
                        tile(item)
                            .gridCellColumns(row.count == 1 ? 2 : 1)
                    }
                }
            }
        }
    }
}

/// The search field above the gallery, drawn as the system’s search fields are: a rounded box with a magnifying glass and,
/// once text is typed, a button that clears it.
struct GallerySearchField: View {
    @Binding var query: String

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search Agents", text: $query)
                .textFieldStyle(.plain)
                .accessibilityLabel("Search agents")
                .accessibilityIdentifier(AccessibilityID.gallerySearch)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear the search")
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.vertical, Theme.Spacing.xs)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
        )
    }
}
