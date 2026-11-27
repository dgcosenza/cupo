import AppKit
import SwiftUI
import CupoCore

/// The General tab: how often agents refresh, how usage is shown, the time format, and startup behaviour.
struct GeneralSettingsTab: View {
    @Environment(AppModel.self) private var appModel
    /// The login item as the system last reported it. Read when the tab appears, after each change and when Cupo becomes
    /// active again, because the item can also be changed in System Settings.
    @State private var loginState: LoginItemState = .off
    @State private var loginChangeFailed = false
    /// `true` while the confirmation for Reset All Settings is open.
    @State private var isConfirmingReset = false

    var body: some View {
        @Bindable var model = appModel
        Form {
            Section {
                Picker("Refresh every", selection: refreshIntervalBinding) {
                    ForEach(AppSettings.allowedRefreshIntervals, id: \.self) { seconds in
                        Text(verbatim: RefreshIntervalChoices.label(seconds: seconds)).tag(seconds)
                    }
                }
                Picker("Show", selection: $model.settings.displayMode) {
                    Text("Remaining — 78% left").tag(UsageDisplayMode.remaining)
                    Text("Used — 22% used").tag(UsageDisplayMode.used)
                }
                Picker("Appearance", selection: $model.settings.appearance) {
                    Text("System").tag(AppAppearance.system)
                    Text("Light").tag(AppAppearance.light)
                    Text("Dark").tag(AppAppearance.dark)
                }
            } footer: {
                Text("System follows the Light or Dark appearance of your Mac.")
            }
            Section {
                Picker("Time format", selection: $model.settings.clockFormat) {
                    ForEach(ClockFormat.allCases, id: \.self) { format in
                        Text(verbatim: ClockFormatChoices.title(for: format, base: model.settings.displayLocale)).tag(format)
                    }
                }
                .accessibilityIdentifier(AccessibilityID.settingsClockFormat)
            } footer: {
                Text(verbatim: ClockFormatChoices.caption(locale: model.settings.displayLocale))
            }
            Section {
                Toggle("Open at login", isOn: openAtLoginBinding)
                    .disabled(!loginState.allowsChange || appModel.isDemo)
                if let notice = LoginItemFeedback.notice(for: loginState, failed: loginChangeFailed, isDemo: appModel.isDemo) {
                    SettingsNote(text: notice.text, needsAttention: notice.needsAttention)
                }
            }
            Section {
                Toggle("Show icon in the Dock", isOn: $model.settings.showDockIcon)
                Toggle("Show the most constrained window on the Dock icon", isOn: $model.settings.showDockBadge)
            } footer: {
                Text("When off, Cupo lives in the menu bar only.")
            }
            Section {
                Button("Reset All Settings…", role: .destructive) {
                    isConfirmingReset = true
                }
                .disabled(appModel.isDataFolderInUse)
            } footer: {
                Text("Agents, usage history and sign-ins are kept.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Reset all settings?",
            isPresented: $isConfirmingReset,
            titleVisibility: .visible
        ) {
            Button("Reset Settings", role: .destructive) {
                appModel.resetPreferences()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every preference returns to its default: refresh interval, display, appearance, clock format, menu bar style, notification levels, the Dock options and the account-label setting. Agents, usage history and sign-ins are kept.")
        }
        .onAppear {
            refreshLoginState()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginState()
        }
        .onChange(of: model.settings.showDockIcon) { _, showDockIcon in
            DockIconService.apply(showDockIcon: showDockIcon)
        }
        .onChange(of: appModel.settings.appearance) { _, appearance in
            AppearanceService.apply(appearance)
        }
    }

    /// The stored interval, shown as the nearest offered one, so an edited value still has a row to select.
    private var refreshIntervalBinding: Binding<Int> {
        Binding(
            get: { RefreshIntervalChoices.nearest(to: appModel.settings.refreshIntervalSeconds) },
            set: { appModel.settings.refreshIntervalSeconds = $0 }
        )
    }

    private var openAtLoginBinding: Binding<Bool> {
        Binding(
            get: { loginState == .on },
            set: { setOpenAtLogin($0) }
        )
    }

    /// Registers or unregisters the login item, then shows what the system now reports and stores that as the saved flag.
    private func setOpenAtLogin(_ enabled: Bool) {
        // A demo session never registers a login item, whatever the switch shows.
        guard !appModel.isDemo else { return }
        do {
            try LoginItemService.setEnabled(enabled)
            loginChangeFailed = false
        } catch {
            loginChangeFailed = true
        }
        refreshLoginState()
        appModel.settings.launchAtLogin = loginState == .on
    }

    /// Reads the login item as the system reports it now. Only the user’s change writes the saved flag, so opening the tab
    /// never changes a setting.
    private func refreshLoginState() {
        loginState = LoginItemService.state
    }
}
