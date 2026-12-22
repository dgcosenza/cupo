import AppKit
import SwiftUI
import CupoCore

/// The Notifications tab: whether Cupo may notify, the warning levels, the reset notice and a test notification.
struct NotificationsSettingsTab: View {
    @Environment(AppModel.self) private var appModel
    /// What macOS currently allows. Read when the tab appears, after each request and when Cupo becomes active again,
    /// because the permission is changed in System Settings.
    @State private var authorization: NotificationAuthorization = .notDetermined
    /// `true` while one permission prompt is already in flight, so the toggle and the button cannot open a second one.
    @State private var isRequestingPermission = false

    var body: some View {
        @Bindable var model = appModel
        let levels = ThresholdRules.displayed(model.settings.warningThresholds)
        Form {
            Section {
                Toggle("Allow notifications", isOn: $model.settings.notificationsEnabled)
                if appModel.isDemo {
                    SettingsNote(text: "Demo mode does not send notifications.")
                } else if let line = NotificationStatusLine.make(
                    authorization: authorization,
                    isAllowedInCupo: model.settings.notificationsEnabled
                ) {
                    SettingsNote(text: line.text, needsAttention: line.needsAttention)
                    switch line.action {
                    case .openSystemSettings?:
                        Button("Open System Settings") {
                            SystemSettingsLink.openNotifications()
                        }
                    case .requestPermission?:
                        Button("Request Permission") {
                            requestPermission()
                        }
                        .disabled(isRequestingPermission)
                    case nil:
                        EmptyView()
                    }
                }
            }
            Section {
                ForEach(levels, id: \.self) { level in
                    levelRow(level: level, count: levels.count)
                }
                ActivatingButton(action: {
                    appModel.settings.warningThresholds = ThresholdRules.adding(to: levels)
                }) { presses in
                    Label {
                        Text("Add Level")
                    } icon: {
                        Image(systemName: "plus.circle")
                            .cupoSymbolEffect(.add, trigger: presses)
                    }
                }
                .disabled(!ThresholdRules.canAdd(count: levels.count))
                .help("Add a warning level. Cupo keeps at most three.")
            } header: {
                Text("Warn at")
            } footer: {
                Text("Cupo sends one notification when a window reaches each level.")
            }
            Section {
                Toggle("Tell me when a window resets", isOn: $model.settings.notifyOnReset)
                Toggle("Warn me when a window is on pace to run out", isOn: $model.settings.notifyOnPace)
            } footer: {
                Text("A pace warning comes once per window, while there is still time before it resets.")
            }
            Section {
                ActivatingButton(action: {
                    NotificationService.shared.sendTest(settings: model.settings)
                }) { presses in
                    Label {
                        Text("Send Test Notification")
                    } icon: {
                        Image(systemName: "bell")
                            .cupoSymbolEffect(.notify, trigger: presses)
                    }
                }
                .disabled(!canSendTest)
            } footer: {
                Text("Sends an example notification with your current settings.")
            }
        }
        .formStyle(.grouped)
        .task {
            await refreshAuthorization()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshAuthorization() }
        }
        .onChange(of: model.settings.notificationsEnabled) { _, enabled in
            guard enabled else { return }
            requestPermission()
        }
    }

    /// One warning level: its value on the left, and on the right a stepper and the button that removes the level.
    private func levelRow(level: Int, count: Int) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Text(verbatim: "\(level)%")
                .monospacedDigit()
            Spacer()
            Stepper(
                value: Binding(
                    get: { level },
                    set: { setLevel(level, to: $0) }
                ),
                in: ThresholdRules.range
            ) {
                EmptyView()
            }
            .accessibilityLabel(String(localized: "Warning level"))
            .accessibilityValue("\(level)%")
            ActivatingButton(action: { removeLevel(level) }) { presses in
                Image(systemName: "minus.circle")
                    .foregroundStyle(.secondary)
                    .cupoSymbolEffect(.remove, trigger: presses)
            }
            .buttonStyle(CupoIconButtonStyle())
            .disabled(!ThresholdRules.canRemove(count: count))
            .help("Remove this warning level")
            .accessibilityLabel(String(localized: "Remove the \(level)% warning level"))
        }
    }

    private var canSendTest: Bool {
        NotificationStatusLine.offersTestNotification(
            authorization: authorization,
            isAllowedInCupo: appModel.settings.notificationsEnabled,
            isDemo: appModel.isDemo
        )
    }

    private func setLevel(_ level: Int, to newLevel: Int) {
        let current = ThresholdRules.displayed(appModel.settings.warningThresholds)
        guard let index = current.firstIndex(of: level) else { return }
        appModel.settings.warningThresholds = ThresholdRules.changing(current, at: index, to: newLevel)
    }

    private func removeLevel(_ level: Int) {
        let current = ThresholdRules.displayed(appModel.settings.warningThresholds)
        guard let index = current.firstIndex(of: level) else { return }
        appModel.settings.warningThresholds = ThresholdRules.removing(at: index, from: current)
    }

    /// Asks macOS for the permission, then reads what the user answered. Demo mode never asks: the prompt would be real,
    /// and the demo promises to change nothing on the Mac.
    private func requestPermission() {
        guard !appModel.isDemo, !isRequestingPermission else { return }
        isRequestingPermission = true
        Task {
            _ = await NotificationService.shared.requestAuthorization()
            await refreshAuthorization()
            isRequestingPermission = false
        }
    }

    private func refreshAuthorization() async {
        // Reading the authorization does not prompt, but a demo session must not touch the notification center at all.
        guard !appModel.isDemo else { return }
        authorization = await NotificationService.shared.currentAuthorization()
    }
}
