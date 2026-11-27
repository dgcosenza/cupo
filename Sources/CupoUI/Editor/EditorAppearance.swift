import SwiftUI
import CupoCore

/// The icon of the agent: a live preview, the choice between the app’s icon and a symbol, the symbol grid and the tint.
struct AppearanceSection: View {
    @Binding var draft: AgentAccount

    var body: some View {
        Section {
            ProviderIconView(account: draft, size: 56)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Spacing.xxs)
            LabeledContent("Icon") {
                Picker("Icon", selection: iconSource) {
                    Text("App icon").tag(EditorIconSource.app)
                    Text("Symbol").tag(EditorIconSource.symbol)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if EditorIconSource.make(symbolName: draft.symbolName) == .symbol {
                SymbolGrid(selectedName: draft.symbolName, onSelect: setSymbol)
            }
            LabeledContent("Tint") {
                TintSwatches(tintHex: draft.tintHex, providerDefault: defaultTint, onSelect: setTint)
            }
        } header: {
            Text("Appearance")
        }
    }

    private var iconSource: Binding<EditorIconSource> {
        Binding(
            get: { EditorIconSource.make(symbolName: draft.symbolName) },
            set: { source in
                var edited = draft
                source.apply(to: &edited)
                draft = edited
            }
        )
    }

    /// The colour the agent’s icon takes when the account has no tint of its own: the provider’s, or the template’s.
    private var defaultTint: Color {
        Color(rgb: ProviderIconTint.rgb(override: nil, fallback: AgentIdentity.make(for: draft).tintHex))
    }

    private func setSymbol(_ name: String) {
        var edited = draft
        edited.symbolName = name
        draft = edited
    }

    private func setTint(_ choice: EditorTint?) {
        var edited = draft
        EditorTints.apply(choice, to: &edited)
        draft = edited
    }
}

/// The curated symbols, eight to a row. The symbol in use is tinted and marked selected for VoiceOver.
struct SymbolGrid: View {
    let selectedName: String?
    let onSelect: (String) -> Void

    var body: some View {
        Grid(horizontalSpacing: Theme.Spacing.xxs, verticalSpacing: Theme.Spacing.xxs) {
            ForEach(Array(EditorSymbols.rows(columns: 8).enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(row) { symbol in
                        cell(for: symbol)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cell(for symbol: EditorSymbol) -> some View {
        let isSelected = symbol.name == selectedName
        return Button {
            onSelect(symbol.name)
        } label: {
            Image(systemName: symbol.name)
                .font(.title3)
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                )
        }
        .buttonStyle(CupoIconButtonStyle())
        .frame(maxWidth: .infinity)
        .help(LocalizedStringKey(symbol.title))
        .accessibilityLabel(LocalizedStringKey(symbol.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The tint swatches: the provider’s own colour first, then the nine presets. The swatch in use has a ring around it.
struct TintSwatches: View {
    let tintHex: String?
    let providerDefault: Color
    let onSelect: (EditorTint?) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            swatch(nil, title: "Provider default", color: providerDefault)
            ForEach(EditorTints.presets) { preset in
                swatch(
                    preset,
                    title: LocalizedStringKey(preset.title),
                    color: Color(hex: preset.hex) ?? Color.secondary
                )
            }
        }
    }

    private func swatch(_ choice: EditorTint?, title: LocalizedStringKey, color: Color) -> some View {
        let isSelected = EditorTints.isSelected(choice, tintHex: tintHex)
        return Button {
            onSelect(choice)
        } label: {
            ZStack {
                if isSelected {
                    Circle()
                        .stroke(Color.primary, lineWidth: 2)
                        .frame(width: 28, height: 28)
                }
                Circle()
                    .fill(color)
                    .frame(width: 20, height: 20)
            }
            .frame(width: 28, height: 28)
        }
        .buttonStyle(CupoIconButtonStyle())
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
