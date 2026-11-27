import SwiftUI
import CupoCore

/// Every component in every state that matters, for visual checks. Pass a section to show that section alone,
/// so each one fits in a single window and can be photographed by itself.
public struct ComponentGallery: View {
    /// A part of the gallery that can be shown on its own.
    public enum Section: String, CaseIterable, Sendable {
        case rings
        case bars
        case gauges
        case rows
        case icons
        case status
        case cards
        case motion

        /// The heading of the section.
        var title: LocalizedStringKey {
            switch self {
            case .rings: return "Rings"
            case .bars: return "Bars"
            case .gauges: return "Window gauges"
            case .rows: return "Window rows"
            case .icons: return "Provider icons"
            case .status: return "Status, badges and countdowns"
            case .cards: return "Agent card"
            case .motion: return "Motion"
            }
        }
    }

    private let section: Section?

    /// Shows every section.
    public init() {
        section = nil
    }

    /// Shows one section.
    public init(section: Section) {
        self.section = section
    }

    public var body: some View {
        let now = Date()
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            ForEach(visibleSections, id: \.self) { section in
                GalleryBlock(title: section.title) {
                    content(for: section, now: now)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.l)
    }

    private var visibleSections: [Section] {
        section.map { [$0] } ?? Section.allCases
    }

    @ViewBuilder
    private func content(for section: Section, now: Date) -> some View {
        switch section {
        case .rings: GalleryRings()
        case .bars: GalleryBars()
        case .gauges: GalleryGauges(now: now)
        case .rows: GalleryRows(now: now)
        case .icons: GalleryIcons()
        case .status: GalleryStatus(now: now)
        case .cards: GalleryCards(now: now)
        case .motion: GalleryMotion()
        }
    }
}

/// A titled block of the gallery.
struct GalleryBlock<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(title)
                .font(.title3.weight(.semibold))
            content
        }
    }
}

/// A small caption that names the samples below it.
struct GalleryCaption: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

/// A caption with the samples it names. The caption sits closer to its samples than to the group above, so the
/// eye pairs them.
struct GalleryGroup<Content: View>: View {
    let caption: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            GalleryCaption(caption)
            content
        }
    }
}
