import Foundation
import SwiftUI
import CupoCore

/// The tile that "Add Agent" offers: an agent Cupo reads by itself, a well-known tool it tracks by hand, or the custom agent.
enum GalleryChoice: Hashable {
    /// An agent read automatically, by its provider kind.
    case provider(ProviderKind)
    /// A well-known tool from the template catalog, tracked by hand.
    case template(AgentTemplate)
}

/// The three categories of the gallery, in the order they are shown.
enum GalleryCategory: CaseIterable {
    /// The agents Cupo reads automatically.
    case readAutomatically
    /// The well-known tools Cupo tracks by hand, from the template catalog.
    case trackedByHand
    /// The custom agent, which the user defines.
    case custom

    /// The heading of the group.
    var title: LocalizedStringKey {
        switch self {
        case .readAutomatically: return "Read automatically"
        case .trackedByHand: return "Tracked by hand"
        case .custom: return "Custom Agent"
        }
    }
}

/// The tiles of the gallery that match a search. Built from the catalogs, so the gallery never lists an agent that the
/// catalogs do not hold, and a search keeps the catalog order of every group.
struct GalleryContent: Equatable {
    /// The built-in agents Cupo reads automatically, in catalog order.
    let readAutomatically: [ProviderKind]
    /// The templates Cupo tracks by hand, in catalog order.
    let trackedByHand: [AgentTemplate]
    /// `true` when the custom agent matches.
    let showsCustom: Bool

    /// The tiles whose name or vendor contains `query`, ignoring case. An empty query shows every tile.
    static func make(query: String) -> GalleryContent {
        let kinds = ProviderGalleryLayout.builtInKinds.filter { kind in
            let descriptor = ProviderCatalog.descriptor(for: kind)
            return GalleryFilter.matches(query: query, name: descriptor.displayName, vendor: descriptor.vendor)
        }
        let templates = AgentTemplateCatalog.all.filter { template in
            GalleryFilter.matches(query: query, name: template.displayName, vendor: template.vendor)
        }
        let custom = ProviderCatalog.descriptor(for: .manual)
        return GalleryContent(
            readAutomatically: kinds,
            trackedByHand: templates,
            showsCustom: GalleryFilter.matches(query: query, name: custom.displayName, vendor: custom.vendor)
        )
    }

    /// `true` when no tile matches, so the gallery shows its empty result instead.
    var isEmpty: Bool {
        readAutomatically.isEmpty && trackedByHand.isEmpty && !showsCustom
    }
}

/// The search rule of the gallery, as a pure function so that it can be tested.
enum GalleryFilter {
    /// `true` when `query` is blank, or when it appears in the name or the vendor, ignoring case and surrounding white space.
    static func matches(query: String, name: String, vendor: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        return name.localizedCaseInsensitiveContains(needle) || vendor.localizedCaseInsensitiveContains(needle)
    }
}
