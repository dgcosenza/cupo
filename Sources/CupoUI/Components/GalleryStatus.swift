import SwiftUI
import CupoCore

/// Every status banner, both refresh indicator states, plan badges and a spread of countdowns.
struct GalleryStatus: View {
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            GalleryGroup(caption: "Status banners, one per status other than ok. A healthy status draws none.") {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    StatusBanner(
                        status: .needsAuthentication("Sign in to Claude Code to see usage."),
                        hint: "Open Claude Code, or run `claude`, to sign in again."
                    )
                    StatusBanner(status: .unavailable("This plan has no usage limits to show."), hint: nil)
                    StatusBanner(status: .failed("The request timed out. Cupo will try again shortly."), hint: nil)
                }
            }
            GalleryGroup(caption: "Refresh indicator, idle and running") {
                HStack(spacing: Theme.Spacing.s) {
                    RefreshIndicator(isRefreshing: false)
                    Text("Idle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    RefreshIndicator(isRefreshing: true)
                        .padding(.leading, Theme.Spacing.m)
                    Text("Refreshing")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            GalleryGroup(caption: "Plan badges, and a blank plan that draws nothing") {
                HStack(spacing: Theme.Spacing.s) {
                    PlanBadge("Pro")
                    PlanBadge("Max")
                    PlanBadge("SuperGrok")
                    PlanBadge("Enterprise plan with extended limits")
                    PlanBadge("")
                }
            }
            GalleryGroup(caption: "Countdowns, from seconds to days") {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    countdown("Under a minute", seconds: 42)
                    countdown("Under an hour", seconds: 725)
                    countdown("Hours", seconds: 14_700)
                    countdown("Days", seconds: 6 * 86_400 + 16 * 3_600)
                }
            }
        }
    }

    private func countdown(_ label: LocalizedStringKey, seconds: TimeInterval) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 140, alignment: .leading)
            CountdownText(to: ResetInstant.rounded(now.addingTimeInterval(seconds)))
                .font(.callout.weight(.semibold))
        }
    }
}
