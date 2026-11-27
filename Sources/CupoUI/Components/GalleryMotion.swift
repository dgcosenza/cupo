import SwiftUI

/// The button styles at rest, hovered and pressed, and the symbol of every motion role, for visual checks. The styles take a
/// forced state, so each look is shown without a pointer.
struct GalleryMotion: View {
    /// The states the styles are shown in, in the order the gallery lays them out.
    private static let states: [(caption: LocalizedStringKey, state: CupoButtonState)] = [
        ("At rest", .rest),
        ("Hovered", .hovered),
        ("Pressed", .pressed),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gridGutter) {
            GalleryGroup(caption: "Card button: lifts under the pointer, sinks when pressed") {
                HStack(alignment: .top, spacing: Theme.gridGutter) {
                    ForEach(Array(GalleryMotion.states.enumerated()), id: \.offset) { _, entry in
                        Button {} label: {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text("Sample card")
                                    .font(.callout.weight(.semibold))
                                GalleryCaption(entry.caption)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .cupoCard(padding: Theme.Spacing.m)
                        }
                        .buttonStyle(CupoCardButtonStyle(forcedState: entry.state))
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            GalleryGroup(caption: "Icon button: the glyph grows, and a rounded background fades in") {
                HStack(spacing: Theme.gridGutter) {
                    ForEach(Array(GalleryMotion.states.enumerated()), id: \.offset) { _, entry in
                        VStack(spacing: Theme.Spacing.xs) {
                            Button {} label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.title3)
                            }
                            .buttonStyle(CupoIconButtonStyle(forcedState: entry.state))
                            GalleryCaption(entry.caption)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            GalleryGroup(caption: "Row button: a rounded highlight under the pointer, and a sink when pressed") {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    ForEach(Array(GalleryMotion.states.enumerated()), id: \.offset) { _, entry in
                        Button {} label: {
                            HStack(spacing: Theme.Spacing.s) {
                                ProviderIconView(kind: .codex, size: 22)
                                Text(entry.caption)
                                    .font(.callout)
                                Spacer(minLength: Theme.Spacing.s)
                            }
                            .padding(Theme.Spacing.xs)
                            .frame(maxWidth: 300, alignment: .leading)
                        }
                        .buttonStyle(CupoRowButtonStyle(forcedState: entry.state))
                    }
                }
            }
            GalleryGroup(caption: "Symbol motion, at rest: one symbol for each role") {
                HStack(spacing: Theme.gridGutter) {
                    ForEach(Array(GalleryMotion.roles.enumerated()), id: \.offset) { _, entry in
                        VStack(spacing: Theme.Spacing.xs) {
                            // A fixed height keeps the captions on one baseline, whatever the height of each symbol.
                            Image(systemName: entry.symbol)
                                .font(.title2)
                                .foregroundStyle(.secondary)
                                .frame(height: 32)
                            GalleryCaption(entry.caption)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    /// One symbol for each motion role, with the role’s name.
    private static let roles: [(caption: LocalizedStringKey, symbol: String)] = [
        ("Refresh", "arrow.clockwise"),
        ("Add", "plus.circle"),
        ("Remove", "minus.circle"),
        ("Edit", "pencil"),
        ("Notify", "bell"),
        ("Success", "checkmark.circle.fill"),
        ("Failure", "xmark.circle.fill"),
        ("Open link", "arrow.up.right.square"),
        ("Attention", "exclamationmark.triangle.fill"),
    ]
}
