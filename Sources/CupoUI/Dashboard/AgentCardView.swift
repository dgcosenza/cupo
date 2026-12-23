import SwiftUI
import CupoCore

/// One agent on the Overview: its header, its status, its windows and its forecast, as a card. A click on the card
/// selects the agent, and a paused agent is drawn faded. A hand-maintained agent also offers Update Usage in its footer,
/// which sits outside the selecting button so the two never compete for a click.
///
/// The card lifts under the pointer as a whole, footer included, and its selecting button sinks while it is pressed. Its
/// gauges draw in from zero the first time it appears, after `entranceDelay`.
///
/// The card reads its reading and its refresh state from its inputs, not from the model. The Overview passes them in, so a
/// refresh of one agent redraws that card alone, and a card whose inputs are unchanged is not drawn again.
@MainActor struct AgentCardView: View, Equatable {
    let account: AgentAccount
    /// The latest reading of this agent, as the model holds it.
    let snapshot: UsageSnapshot?
    /// `true` while a refresh of this agent is in flight.
    let isRefreshing: Bool
    /// The moment the windows are read at. The Overview advances it every 30 seconds.
    let now: Date
    /// When set, the card’s gauges draw in from zero after this delay the first time the card appears.
    var entranceDelay: TimeInterval? = nil
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.cupoMotion) private var motion
    /// `true` while the pointer is over the card, which lifts it.
    @State private var isHovered = false

    /// Two cards are equal when they would show the same thing. The environment is not compared: it does not change what the
    /// card shows, and the card redraws itself when a setting it reads changes.
    nonisolated static func == (lhs: AgentCardView, rhs: AgentCardView) -> Bool {
        lhs.account == rhs.account && lhs.snapshot == rhs.snapshot && lhs.isRefreshing == rhs.isRefreshing
            && lhs.now == rhs.now && lhs.entranceDelay == rhs.entranceDelay
    }

    var body: some View {
        let descriptor = ProviderCatalog.descriptor(for: account.provider)
        let identity = AgentIdentity.make(for: account)
        let windows = (snapshot?.windows ?? []).map { $0.projected(at: now) }
        // Each window is presented once per render, and the card’s speech and identifier both read these presentations.
        let presentations = windows.map { window in
            WindowPresentation(window: window, mode: model.settings.displayMode,
                               locale: model.settings.displayLocale, now: now)
        }
        let allowsMovement = motion.allowsMovement
        let lift = CupoCardLook.make(state: isHovered ? .hovered : .rest, allowsMovement: allowsMovement)
        VStack(alignment: .leading, spacing: 0) {
            Button {
                router.showAgent(account.id)
            } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    AgentCardHeader(account: account, identity: identity, snapshot: snapshot, now: now,
                                    isRefreshing: isRefreshing)
                    if let status = snapshot?.status, !status.isOK {
                        StatusBanner(status: status, hint: AgentStatusHint.make(for: status, descriptor: descriptor))
                    }
                    AgentCardWindows(windows: windows, snapshot: snapshot, isEnabled: account.isEnabled,
                                     entranceDelay: entranceDelay)
                    if AgentCardLayout.showsForecastFooter(status: snapshot?.status, isEnabled: account.isEnabled),
                       let window = AgentCardLayout.forecastWindow(windows) {
                        Divider()
                        ForecastFooter(
                            window: window,
                            windowCount: windows.count,
                            history: model.history(for: account.id, windowID: window.id),
                            now: now,
                            readingDate: AgentDetailPresentation.readingDate(snapshot, now: now)
                        )
                    }
                }
                .padding(Theme.cardPadding)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            // The card as a whole lifts, so this button only sinks; the spoken label is the card’s own sentence.
            .buttonStyle(CupoCardButtonStyle(lifts: false))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(speech(identity: identity, snapshot: snapshot, windows: windows, presentations: presentations))
            .accessibilityAddTraits(.isButton)
            if UsageUpdateRules.offers(to: descriptor, snapshot: snapshot) {
                AgentCardUpdateFooter(account: account, windows: windows)
            } else if let status = snapshot?.status, StatusPresentation.needsFullDiskAccess(status) {
                AgentCardFullDiskAccessFooter()
            }
        }
        // The content stays at the top; the grid may give the card the height of the tallest card of its row, and the
        // extra space then falls below the content.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cupoCard(padding: 0, hoverShadow: false)
        .modifier(CupoCardLift(look: lift))
        .environment(\.cupoHovered, isHovered)
        .animation(motion.animation(Motion.hover), value: isHovered)
        .onHover { isHovered = $0 }
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous))
        .opacity(account.isEnabled ? 1 : Theme.disabledCardOpacity)
        // A card that scrolls towards the edge of the Overview fades and shrinks slightly, so the edge reads as a limit.
        .scrollTransition { content, phase in
            content
                .opacity(phase.isIdentity ? 1 : 0.9)
                .scaleEffect(phase.isIdentity || !allowsMovement ? 1 : 0.985)
        }
        .contextMenu {
            AgentMenuItems(account: account)
        }
        .overviewCardIdentifier(account.id, clockTimes: presentations.compactMap(\.absoluteTime))
    }

    /// The sentence VoiceOver reads for the card: the agent, its status, and each window with its countdown and its clock time.
    /// `presentations` holds one presentation per window, in the order of `windows`.
    private func speech(identity: AgentIdentity, snapshot: UsageSnapshot?, windows: [QuotaWindow],
                        presentations: [WindowPresentation]) -> String {
        let locale = model.settings.displayLocale
        let speechWindows = zip(windows, presentations).map { pair -> AgentCardSpeech.Window in
            let (window, presentation) = pair
            let shown = window.projected(at: now)
            // The spoken clock time is the rounded reset, the same instant the visible clock time and countdown are written from.
            let clockTime = shown.isDisabled ? nil : shown.resetsAt.map { ClockTimeText.make(ResetInstant.rounded($0), locale: locale) }
            return AgentCardSpeech.Window(label: presentation.accessibilityLabel, clockTime: clockTime)
        }
        return AgentCardSpeech.make(
            name: account.name,
            subtitle: AgentSubtitle.make(vendor: identity.vendor, isEnabled: account.isEnabled,
                                         snapshot: snapshot, now: now),
            plan: snapshot?.planName,
            status: snapshot?.status.message,
            windows: speechWindows
        )
    }
}

/// The footer of a hand-maintained agent: the Update Usage button and, while a window needs its usage entered, the line that
/// says why. Shared with the component gallery, which shows it on sample cards.
struct AgentCardUpdateFooter: View {
    let account: AgentAccount
    let windows: [QuotaWindow]
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
                .padding(.horizontal, Theme.cardPadding)
            HStack(alignment: .center, spacing: Theme.Spacing.s) {
                // A window that has never been entered and one that has reset get the same prompt, so the button is as
                // prominent for both.
                if let prompt = UpdatePrompt.make(windows: windows) {
                    Text(verbatim: prompt.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Theme.Spacing.xs)
                Button("Update Usage…") {
                    router.presentUsageUpdate(account.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Enter the current usage of this agent")
            }
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, Theme.Spacing.s)
        }
    }
}

/// The footer of a card whose provider needs macOS Full Disk Access (such as Gemini reading Chrome’s cookies).
/// Sits outside the card’s selecting button so clicking it opens System Settings directly.
struct AgentCardFullDiskAccessFooter: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
                .padding(.horizontal, Theme.cardPadding)
            HStack(alignment: .center, spacing: Theme.Spacing.s) {
                Text("System Settings permission required")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Spacing.xs)
                Button("Open Full Disk Access…") {
                    SystemSettingsLink.openFullDiskAccess()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Open System Settings › Privacy & Security › Full Disk Access")
            }
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, Theme.Spacing.s)
        }
    }
}

/// The card’s top line: the icon, the name and the subtitle, then the plan and the refresh indicator. The icon gives one
/// soft pop each time a refresh delivers a new reading.
struct AgentCardHeader: View {
    let account: AgentAccount
    /// The agent’s vendor, which the subtitle names: the template’s for an agent made from one.
    let identity: AgentIdentity
    let snapshot: UsageSnapshot?
    let now: Date
    /// `true` while a refresh of the agent is in flight, which turns the refresh indicator.
    let isRefreshing: Bool

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.s) {
            ProviderIconView(account: account, size: 32, popTrigger: snapshot?.lastSuccessAt)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(verbatim: AgentSubtitle.make(
                    vendor: identity.vendor,
                    isEnabled: account.isEnabled,
                    snapshot: snapshot,
                    now: now
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let plan = snapshot?.planName {
                PlanBadge(plan)
            }
            RefreshIndicator(isRefreshing: isRefreshing)
        }
    }
}
