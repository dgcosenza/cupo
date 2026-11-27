import SwiftUI
import CupoCore

/// One built-in agent in the gallery. The whole tile is a button: choosing it opens that agent’s form.
struct ProviderTile: View {
    let kind: ProviderKind
    /// The detection badge, or `nil` for the custom agent, which is never detected.
    let badge: DetectionBadge?
    let onChoose: (GalleryChoice) -> Void

    var body: some View {
        let descriptor = ProviderCatalog.descriptor(for: kind)
        Button {
            onChoose(.provider(kind))
        } label: {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                ProviderIconView(kind: kind, size: 36)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(LocalizedStringKey(descriptor.displayName))
                        .font(.headline)
                    Text(LocalizedStringKey(descriptor.vendor))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(LocalizedStringKey(descriptor.windowSummary))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let badge {
                        DetectionBadgeView(badge: badge)
                            .padding(.top, Theme.Spacing.xxs)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .cupoCard(padding: Theme.Spacing.s, hoverShadow: false)
        }
        // The tile is a card, so it lifts under the pointer and sinks when pressed.
        .buttonStyle(CupoCardButtonStyle())
        .accessibilityIdentifier(AccessibilityID.gallery(kind))
        // Tiles in one row share its height, so a tile with a longer summary does not leave its neighbour short.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// One well-known tool in the gallery, tracked by hand: its icon, name, vendor and what it tracks. The whole tile is a
/// button: choosing it opens a form already filled in for that tool.
struct TemplateTile: View {
    let template: AgentTemplate
    let onChoose: (GalleryChoice) -> Void

    var body: some View {
        Button {
            onChoose(.template(template))
        } label: {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                ProviderIconView(template: template, size: 36)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(LocalizedStringKey(template.displayName))
                        .font(.headline)
                    Text(LocalizedStringKey(template.vendor))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(LocalizedStringKey(template.summary))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .cupoCard(padding: Theme.Spacing.s, hoverShadow: false)
        }
        .buttonStyle(CupoCardButtonStyle())
        .accessibilityIdentifier(AccessibilityID.galleryTemplate(template.id))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
