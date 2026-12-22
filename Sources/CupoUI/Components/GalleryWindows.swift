import SwiftUI
import CupoCore

/// Window gauges in every state that matters, three to a row, each captioned with its state.
struct GalleryGauges: View {
    let now: Date

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.gridGutter, alignment: .top), count: 3),
                  alignment: .leading, spacing: Theme.gridGutter) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    GalleryCaption(cell.caption)
                    WindowGaugeView(window: cell.window, ringSize: cell.ringSize)
                }
                .cupoCard()
            }
        }
    }

    private struct Cell {
        let caption: LocalizedStringKey
        let window: QuotaWindow
        let ringSize: CGFloat
    }

    private var cells: [Cell] {
        var result: [Cell] = GallerySamples.usageLevels.map { level in
            Cell(caption: "Used \(GallerySamples.percentLabel(level))",
                 window: GallerySamples.window(used: level, now: now), ringSize: 56)
        }
        result.append(Cell(caption: "Disabled",
                           window: GallerySamples.window(used: 0, resetIn: nil, disabled: true, now: now), ringSize: 56))
        result.append(Cell(caption: "Not started, with a note",
                           window: GallerySamples.window(used: 0, resetIn: nil,
                                                         note: "Starts with your next request", now: now), ringSize: 56))
        result.append(Cell(caption: "Not entered yet: no ring, no colour",
                           window: GallerySamples.window(used: 0, resetIn: 7_800, note: WindowNotes.notEntered,
                                                         reading: .missing, now: now), ringSize: 56))
        result.append(Cell(caption: "Outdated: no ring, no colour",
                           window: GallerySamples.window(used: 0, resetIn: 7_800,
                                                         note: WindowNotes.notUpdatedSinceReset,
                                                         reading: .outdated, now: now), ringSize: 56))
        result.append(Cell(caption: "Reset time unknown",
                           window: GallerySamples.window(used: 0.5, resetIn: nil, now: now), ringSize: 56))
        result.append(Cell(caption: "Long title",
                           window: GallerySamples.window(id: "claude-weekly",
                                                         title: "Claude and GPT models, shared weekly allowance",
                                                         kind: .weekly, used: 0.61, resetIn: 273_600,
                                                         duration: 604_800, now: now), ringSize: 56))
        result.append(Cell(caption: "Weekly, 72 pt ring",
                           window: GallerySamples.window(id: "weekly", title: "Weekly", kind: .weekly, used: 0.42,
                                                         resetIn: 432_000, duration: 604_800, now: now), ringSize: 72))
        result.append(Cell(caption: "Reset passed a minute ago",
                           window: GallerySamples.window(used: 0.7, resetIn: -60, now: now), ringSize: 56))
        return result
    }
}

/// Window rows in every usage level and in the states that change their layout, in two popover-width cards.
struct GalleryRows: View {
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: Theme.gridGutter) {
            usageCard
            statesCard
        }
    }

    private var usageCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            GalleryCaption("Usage levels")
            ForEach(GallerySamples.usageLevels, id: \.self) { level in
                WindowRowView(window: GallerySamples.window(used: level, now: now))
            }
        }
        .frame(width: 308, alignment: .leading)
        .cupoCard()
    }

    private var statesCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            GalleryCaption("States")
            WindowRowView(window: GallerySamples.window(used: 0.2, disabled: true, now: now))
            WindowRowView(window: GallerySamples.window(used: 0, resetIn: nil,
                                                        note: "Starts with your next request", now: now))
            WindowRowView(window: GallerySamples.window(used: 0, resetIn: 7_800, note: WindowNotes.notEntered,
                                                        reading: .missing, now: now))
            WindowRowView(window: GallerySamples.window(used: 0, resetIn: 7_800,
                                                        note: WindowNotes.notUpdatedSinceReset,
                                                        reading: .outdated, now: now))
            WindowRowView(window: GallerySamples.window(used: 0.5, resetIn: nil, now: now))
            WindowRowView(window: GallerySamples.window(id: "claude-weekly",
                                                        title: "Claude and GPT models, shared weekly allowance",
                                                        kind: .weekly, used: 0.61, resetIn: 273_600,
                                                        duration: 604_800, now: now))
            // The heading as a card draws it, with the agents its fact names beneath it.
            WindowGroupHeading(
                name: "Gemini Models",
                facts: [UsageFact(label: "Gemini Models", value: "Gemini Flash, Gemini Pro")],
                titleFont: .caption,
                membersFont: .caption2,
                usesSecondaryTitle: true
            )
            .padding(.top, Theme.Spacing.xs)
            WindowRowView(window: GallerySamples.window(id: "gemini-5h", title: "5-hour window",
                                                        group: "Gemini Models", used: 0.1, resetIn: 9_000, now: now))
            WindowRowView(window: GallerySamples.window(id: "gemini-weekly", title: "Weekly", kind: .weekly,
                                                        group: "Gemini Models", used: 1, resetIn: 366_000,
                                                        duration: 604_800, now: now))
        }
        .frame(width: 308, alignment: .leading)
        .cupoCard()
    }
}

/// Agent cards: a full card with a banner, two gauges and a forecast, and a paused agent.
struct GalleryCards: View {
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gridGutter) {
            GalleryGroup(caption: "Tracked agent, with a status banner, two gauges and a forecast") {
                trackedCard
            }
            GalleryGroup(caption: "Paused agent, drawn at 55% opacity") {
                pausedCard
            }
            GalleryGroup(caption: "Hand-maintained agent: one window entered, one not yet, with the Update Usage footer") {
                handMaintainedCard(subtitle: "Entered by you · 3h ago", windows: [
                    GallerySamples.window(id: "manual:five", title: "5-hour window", used: 0.35, resetIn: 7_800,
                                          now: now),
                    GallerySamples.window(id: "manual:weekly", title: "Weekly", kind: .weekly, used: 0,
                                          resetIn: 432_000, duration: 604_800, note: ManualWindowNote.notEntered, reading: .missing, now: now),
                ])
            }
            GalleryGroup(caption: "Hand-maintained agent with nothing entered yet: the footer says how to start") {
                handMaintainedCard(subtitle: "Entered by you", windows: [
                    GallerySamples.window(id: "manual:five", title: "5-hour window", used: 0, resetIn: 7_800,
                                          note: ManualWindowNote.notEntered, reading: .missing, now: now),
                    GallerySamples.window(id: "manual:weekly", title: "Weekly", kind: .weekly, used: 0,
                                          resetIn: 432_000, duration: 604_800, note: ManualWindowNote.notEntered, reading: .missing, now: now),
                ])
            }
        }
    }

    /// A hand-maintained agent’s card: its header, its windows side by side, and the footer that offers Update Usage.
    /// The subtitle is passed in, because it says whether anything has been entered.
    private func handMaintainedCard(subtitle: String, windows: [QuotaWindow]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack(alignment: .center, spacing: Theme.Spacing.s) {
                    ProviderIconView(kind: .manual, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Custom Agent")
                            .font(.headline)
                        Text(verbatim: subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: Theme.Spacing.xs)
                }
                HStack(alignment: .top, spacing: Theme.gridGutter) {
                    ForEach(windows) { window in
                        WindowGaugeView(window: window, ringSize: 56)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(Theme.cardPadding)
            AgentCardUpdateFooter(account: GallerySamples.handMaintainedAccount, windows: windows)
        }
        .frame(width: 408, alignment: .leading)
        .cupoCard(padding: 0)
    }

    private var trackedCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .center, spacing: Theme.Spacing.s) {
                ProviderIconView(kind: .claudeCode, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Claude Code")
                        .font(.headline)
                    Text("Anthropic · Updated 2m ago")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: Theme.Spacing.xs)
                PlanBadge("Max")
                RefreshIndicator(isRefreshing: false)
            }
            StatusBanner(
                status: .needsAuthentication("Sign in to Claude Code to see usage."),
                hint: "Open Claude Code, or run `claude`, to sign in again."
            )
            HStack(alignment: .top, spacing: Theme.gridGutter) {
                WindowGaugeView(window: GallerySamples.window(used: 0.22, now: now))
                    .frame(maxWidth: .infinity, alignment: .leading)
                WindowGaugeView(window: GallerySamples.window(id: "weekly", title: "Weekly", kind: .weekly,
                                                              used: 0.61, resetIn: 273_600, duration: 604_800, now: now))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            // Two windows, so the forecast names the window it describes, exactly as a card does.
            Label(
                ForecastFooterText.make(
                    window: GallerySamples.window(id: "weekly", title: "Weekly", kind: .weekly, used: 0.61,
                                                  resetIn: 273_600, duration: 604_800, now: now),
                    windowCount: 2,
                    sentence: "On pace to reach 64% by the reset"
                ),
                systemImage: "chart.line.uptrend.xyaxis"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(width: 408, alignment: .leading)
        .cupoCard()
    }

    private var pausedCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .center, spacing: Theme.Spacing.s) {
                ProviderIconView(kind: .codex, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Codex")
                        .font(.headline)
                    Text("Paused")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: Theme.Spacing.xs)
                PlanBadge("Plus")
            }
            WindowGaugeView(window: GallerySamples.window(used: 0.88, now: now), ringSize: 72)
        }
        .frame(width: 408, alignment: .leading)
        .cupoCard()
        .opacity(Theme.disabledCardOpacity)
    }
}
