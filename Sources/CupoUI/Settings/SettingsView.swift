import SwiftUI

/// The Settings window: five tabs of grouped forms. The tab that the router requests (`--show settings:<tab>`) opens
/// first, and the request is then consumed, so a later opening of the window starts on the tab the user last chose.
public struct SettingsView: View {
    @Environment(AppRouter.self) private var router
    /// The tab the user chose, or the one the router requested. `nil` until either happens.
    @State private var chosenTab: SettingsTab?

    public init() {}

    public var body: some View {
        TabView(selection: selection) {
            Tab(SettingsTab.general.title, systemImage: SettingsTab.general.symbolName, value: SettingsTab.general) {
                GeneralSettingsTab()
            }
            Tab(SettingsTab.menubar.title, systemImage: SettingsTab.menubar.symbolName, value: SettingsTab.menubar) {
                MenuBarSettingsTab()
            }
            Tab(SettingsTab.notifications.title, systemImage: SettingsTab.notifications.symbolName, value: SettingsTab.notifications) {
                NotificationsSettingsTab()
            }
            Tab(SettingsTab.privacy.title, systemImage: SettingsTab.privacy.symbolName, value: SettingsTab.privacy) {
                PrivacySettingsTab()
            }
            Tab(SettingsTab.about.title, systemImage: SettingsTab.about.symbolName, value: SettingsTab.about) {
                AboutSettingsTab()
            }
        }
        .frame(width: 520)
        // Reports the height of the tab in view, so the window that hosts the settings fits every tab, not just the first.
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            adoptRequestedTab()
        }
        .onChange(of: router.requestedSettingsTab) {
            adoptRequestedTab()
        }
    }

    /// The tab on show: the one the user chose, else the one the router requests, else General. The request is read while
    /// the first layout runs, so the window is sized for the requested tab from the start instead of being resized later.
    private var selection: Binding<SettingsTab> {
        Binding(
            get: { chosenTab ?? SettingsTab(requested: router.requestedSettingsTab) ?? .general },
            set: { chosenTab = $0 }
        )
    }

    /// Makes the requested tab the chosen one and consumes the request. Nothing happens when no tab was requested.
    private func adoptRequestedTab() {
        guard let requested = SettingsTab(requested: router.requestedSettingsTab) else { return }
        chosenTab = requested
        router.requestedSettingsTab = nil
    }
}
