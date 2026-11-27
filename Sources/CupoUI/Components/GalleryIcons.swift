import SwiftUI
import CupoCore

/// Every agent’s icon at 20, 32 and 56 points, and accounts whose icons are overridden.
struct GalleryIcons: View {
    private let sizes: [CGFloat] = [20, 32, 56]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.m) {
                Text("Agent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 170, alignment: .leading)
                ForEach(sizes, id: \.self) { size in
                    Text(verbatim: "\(Int(size)) pt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 56, alignment: .leading)
                }
            }
            ForEach(ProviderKind.allCases, id: \.self) { kind in
                iconRow(LocalizedStringKey(ProviderCatalog.descriptor(for: kind).displayName)) { size in
                    ProviderIconView(kind: kind, size: size)
                }
            }
            Divider()
                .padding(.vertical, Theme.Spacing.xxs)
            GalleryCaption("Account overrides: symbol and tint, tint only, and a symbol that does not exist")
            iconRow("Codex, symbol bolt.fill") { size in
                ProviderIconView(account: GallerySamples.symbolAccount, size: size)
            }
            iconRow("Grok Build, tint #0A84FF") { size in
                ProviderIconView(account: GallerySamples.tintAccount, size: size)
            }
            iconRow("Claude Code, missing symbol") { size in
                ProviderIconView(account: GallerySamples.missingSymbolAccount, size: size)
            }
            Divider()
                .padding(.vertical, Theme.Spacing.xxs)
            GalleryCaption("The same symbol on each tint preset: a light tint takes a black symbol, the others a white one")
            HStack(spacing: Theme.Spacing.s) {
                ForEach(EditorTints.presets) { tint in
                    ProviderIconView(
                        account: AgentAccount(name: tint.title, provider: .codex, symbolName: "bolt.fill", tintHex: tint.hex),
                        size: 32
                    )
                }
            }
        }
    }

    /// One row: the agent’s name, then its icon at each size.
    private func iconRow<Icon: View>(_ name: LocalizedStringKey, @ViewBuilder icon: @escaping (CGFloat) -> Icon) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            Text(name)
                .font(.callout)
                .frame(width: 170, alignment: .leading)
            ForEach(sizes, id: \.self) { size in
                icon(size)
                    .frame(width: 56, height: 56, alignment: .leading)
            }
        }
    }
}
