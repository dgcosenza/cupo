import SwiftUI
import CupoCore

/// The hand-entered windows of a custom agent: one section per window, then the button that adds another.
struct ManualWindowsSections: View {
    @Binding var draft: AgentAccount
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach($draft.manualWindows) { $window in
            Section {
                ManualWindowRows(window: $window) {
                    removeWindow($window.wrappedValue.id)
                }
            } header: {
                Text(verbatim: ManualWindowEdit.displayTitle($window.wrappedValue.title))
            }
        }
        Section {
            ActivatingButton(action: { addWindow() }) { presses in
                Label {
                    Text("Add Window")
                } icon: {
                    Image(systemName: "plus")
                        .cupoSymbolEffect(.add, trigger: presses)
                }
            }
            .help("Add another window to this agent")
        } footer: {
            if draft.manualWindows.isEmpty {
                Text("This agent needs at least one window.")
            }
        }
    }

    private func addWindow() {
        var edited = draft
        edited.manualWindows.append(ManualWindowEdit.newWindow(now: model.now))
        draft = edited
    }

    private func removeWindow(_ id: UUID) {
        var edited = draft
        edited.manualWindows.removeAll { $0.id == id }
        draft = edited
    }
}

/// The fields of one window: its title, length, used share and next reset, and the button that removes it.
struct ManualWindowRows: View {
    @Binding var window: ManualWindow
    let onRemove: () -> Void
    /// `true` once the user has chosen Custom. That choice keeps the length as it is and shows the hours field.
    @State private var isCustomLength: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.cupoMotion) private var motion
    /// How many times Remove Window was pressed, which plays the symbol's motion once per press.
    @State private var removals = 0

    init(window: Binding<ManualWindow>, onRemove: @escaping () -> Void) {
        _window = window
        self.onRemove = onRemove
        _isCustomLength = State(initialValue: WindowLength.preset(forPeriod: window.wrappedValue.periodSeconds) == nil)
    }

    var body: some View {
        LabeledContent("Title") {
            TextField(text: $window.title, prompt: Text("Window title")) {
                EmptyView()
            }
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
            .accessibilityLabel("Title")
        }
        LabeledContent("Length") {
            Picker("Length", selection: lengthSelection) {
                ForEach(WindowLength.presets, id: \.self) { length in
                    Text(lengthTitle(length)).tag(length)
                }
                Text("Custom").tag(WindowLength.custom)
            }
            .labelsHidden()
        }
        if lengthSelection.wrappedValue == .custom {
            LabeledContent("Hours") {
                HStack(spacing: Theme.Spacing.xs) {
                    TextField(value: hoursBinding, format: .number) {
                        EmptyView()
                    }
                    .multilineTextAlignment(.trailing)
                    .frame(width: 64)
                    .accessibilityLabel("Hours")
                    Stepper("Hours", value: hoursBinding, in: ManualWindowEdit.customHourRange)
                        .labelsHidden()
                }
            }
        }
        if ManualWindowEdit.offersMonthlyChoice(window) {
            LabeledContent("Resets") {
                Picker("Resets", selection: monthlyBinding) {
                    Text("On the same day each month").tag(true)
                    Text("Every 30 days").tag(false)
                }
                .labelsHidden()
            }
        }
        LabeledContent("Used") {
            // Read again every minute, so a period that ends while the editor is open shows the share the Overview now counts.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                HStack(spacing: Theme.Spacing.xs) {
                    // Continuous on purpose: a stepped slider draws a tick for every percent. The value is rounded on entry.
                    Slider(value: usedBinding(now: context.date), in: 0...100)
                        .accessibilityLabel("Used")
                    Text(verbatim: ManualWindowEdit.shownUsedPercent(of: window, at: context.date)
                        .map { PercentFormatter.percent($0 / 100) } ?? "—")
                        .monospacedDigit()
                        .contentTransition(motion.allowsMovement ? .numericText() : .identity)
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
        LabeledContent(resetTitle) {
            // Read again every minute, so a reset that passes while the editor is open moves on screen with the clock.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                DatePicker(
                    resetTitle,
                    selection: resetBinding(now: context.date),
                    in: ManualWindowEdit.resetRange(of: window, now: context.date),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .environment(\.locale, model.settings.displayLocale)
            }
        }
        if window.scheduleIsPlaceholder {
            Text("Cupo suggests this date. Check it: entering the usage or a new date confirms it.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        Button(role: .destructive) {
            removals += 1
            onRemove()
        } label: {
            Label {
                Text("Remove Window")
            } icon: {
                Image(systemName: "minus.circle")
                    .cupoSymbolEffect(.remove, trigger: removals)
            }
        }
        .help("Remove this window")
    }

    /// The length the picker shows: Custom while the user has chosen it, otherwise the preset of the window’s length.
    private var lengthSelection: Binding<WindowLength> {
        Binding(
            get: {
                if isCustomLength {
                    return .custom
                }
                return WindowLength.preset(forPeriod: window.periodSeconds) ?? .custom
            },
            set: { length in
                guard length != .custom else {
                    isCustomLength = true
                    return
                }
                isCustomLength = false
                var edited = window
                ManualWindowEdit.applyPreset(length, to: &edited, now: model.now)
                window = edited
            }
        )
    }

    private var hoursBinding: Binding<Int> {
        Binding(
            get: { ManualWindowEdit.customHours(forPeriod: window.periodSeconds) },
            set: { hours in
                var edited = window
                ManualWindowEdit.setCustomHours(hours, on: &edited, now: model.now)
                window = edited
            }
        )
    }

    /// The used share as the Overview counts it at `now`. Changing it stamps the moment of the change, read from the
    /// model’s clock as the change is made.
    private func usedBinding(now: Date) -> Binding<Double> {
        Binding(
            get: { ManualWindowEdit.usedPercent(of: window, at: now) },
            set: { percent in
                var edited = window
                ManualWindowEdit.setUsed(percent, on: &edited, now: model.now)
                window = edited
            }
        )
    }

    /// Whether a monthly window resets on the same day each month. A change goes through the editor’s rule, which settles
    /// the entered usage first, so the change never makes an earlier period’s share count again.
    private var monthlyBinding: Binding<Bool> {
        Binding(
            get: { window.followsCalendarMonth },
            set: { follows in
                var edited = window
                ManualWindowEdit.setFollowsCalendarMonth(follows, on: &edited, now: model.now)
                window = edited
            }
        )
    }

    /// The reset field’s label. A suggested reset is labelled so that it is not taken for a reset the person has set.
    private var resetTitle: LocalizedStringKey {
        window.scheduleIsPlaceholder ? "Resets — check this date" : "Next reset"
    }

    /// The next reset as the picker shows it at `now`: the first reset of the window’s schedule after `now`, rounded to its
    /// minute as the cards show it, so a window that follows the calendar month shows its real next date. Choosing a time
    /// makes it the anchor.
    private func resetBinding(now: Date) -> Binding<Date> {
        Binding(
            get: { ManualWindowEdit.shownReset(of: window, now: now) },
            set: { date in
                var edited = window
                ManualWindowEdit.setNextReset(date, on: &edited, now: model.now)
                window = edited
            }
        )
    }

    private func lengthTitle(_ length: WindowLength) -> LocalizedStringKey {
        switch length {
        case .fiveHours: return "5 hours"
        case .oneDay: return "1 day"
        case .sevenDays: return "7 days"
        case .thirtyDays: return "30 days"
        case .custom: return "Custom"
        }
    }
}
