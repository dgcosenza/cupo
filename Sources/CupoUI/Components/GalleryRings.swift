import SwiftUI
import CupoCore

/// Rings at the sizes they are used at, and bars, each in every usage level and in the disabled state.
struct GalleryRings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            GalleryGroup(caption: "Rings at 56 pt, line width 8") {
                HStack(alignment: .top, spacing: Theme.Spacing.m) {
                    ForEach(GallerySamples.usageLevels, id: \.self) { level in
                        VStack(spacing: Theme.Spacing.xs) {
                            UsageRing(usedFraction: level, lineWidth: 8)
                                .frame(width: 56, height: 56)
                            Text(verbatim: GallerySamples.percentLabel(level))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            GalleryGroup(caption: "Sidebar rings at 16 pt, line width 3, and a disabled one") {
                HStack(spacing: Theme.Spacing.m) {
                    ForEach(GallerySamples.usageLevels, id: \.self) { level in
                        UsageRing(usedFraction: level, lineWidth: 3)
                            .frame(width: 16, height: 16)
                    }
                    UsageRing(usedFraction: 0.5, lineWidth: 3, isDisabled: true)
                        .frame(width: 16, height: 16)
                }
            }
            GalleryGroup(caption: "Sidebar indicators on an accent row, each on its chip so it stays legible on the highlight") {
                HStack(spacing: Theme.Spacing.s) {
                    ForEach([0.1, 0.5, 0.85, 1.0], id: \.self) { level in
                        SidebarIndicatorView(indicator: .ring(
                            usedFraction: level,
                            gaugeFraction: 1 - level,
                            mode: .remaining,
                            spoken: String(localized: "Most constrained window, \(Int(((1 - level) * 100).rounded())) percent left")
                        ))
                    }
                    SidebarIndicatorView(indicator: .status(symbol: "exclamationmark.triangle.fill",
                                                            needsAttention: true, spoken: "Could not update"))
                    SidebarIndicatorView(indicator: .paused)
                }
                .padding(Theme.Spacing.xs)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: Theme.Spacing.s, style: .continuous))
            }
            GalleryGroup(caption: "Detail rings at 112 pt, line width 12, and a disabled one") {
                HStack(alignment: .top, spacing: Theme.Spacing.l) {
                    ForEach([0.42, 0.88, 1.0], id: \.self) { level in
                        UsageRing(usedFraction: level, lineWidth: 12)
                            .frame(width: 112, height: 112)
                    }
                    UsageRing(usedFraction: 0.3, lineWidth: 12, isDisabled: true)
                        .frame(width: 112, height: 112)
                }
            }
        }
    }
}

/// Usage bars in every usage level and in the disabled state.
struct GalleryBars: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ForEach(GallerySamples.usageLevels, id: \.self) { level in
                barRow(Text(verbatim: GallerySamples.percentLabel(level)), level: level, isDisabled: false)
            }
            barRow(Text("Disabled"), level: 0.4, isDisabled: true)
        }
        .frame(maxWidth: 420, alignment: .leading)
    }

    private func barRow(_ label: Text, level: Double, isDisabled: Bool) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            label
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            UsageBar(usedFraction: level, height: 6, isDisabled: isDisabled)
        }
    }
}
