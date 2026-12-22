import AppKit
import SwiftUI
import CupoCore
import CupoUI

/// The app: the main window, the menu bar item and the Settings scene. The model is created and started here, so it
/// keeps refreshing even when no window is open.
@main
struct CupoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: AppModel
    @State private var router: AppRouter
    @State private var aiRewire = AIRewireAction()
    private let options: LaunchOptions

    init() {
        let options = LaunchOptions.parse(
            arguments: Array(CommandLine.arguments.dropFirst()),
            environment: ProcessInfo.processInfo.environment
        )
        let model = AppModelFactory.makeModel(for: options)
        let router = AppRouter()
        NotificationWiring.connect(model)
        _model = State(initialValue: model)
        _router = State(initialValue: router)
        self.options = options
        Self.reportProblems(options.problems)
        AppDelegate.applyAppearance(options.appearance)
        AppDelegate.applyLaunch(options)
        let aiRewire = self.aiRewire

        Task { @MainActor in
            await model.start()
            // Demo mode never looks for agents, so the question that these routes show is filled with synthetic agents.
            // Outside demo mode `setDemoDiscovery` does nothing, and the real discovery stands.
            switch options.route {
            case .welcome:
                model.setDemoDiscovery(DemoDiscovery.firstLaunch, scope: .firstLaunch)
            case .newAgents:
                model.setDemoDiscovery(DemoDiscovery.newAgents, scope: .newSinceLastOffer)
            case .scan:
                model.setDemoDiscovery(DemoDiscovery.scan, scope: .everything)
            default:
                break
            }
            // The saved state has loaded, so the launch route can see the real accounts and onboarding state.
            router.apply(
                options.route,
                accounts: model.accounts,
                hasCompletedOnboarding: model.settings.hasCompletedOnboarding
            )
            AppDelegate.didLoad(model: model, router: router, aiRewire: aiRewire, options: options)
        }
    }

    var body: some Scene {
        Window("Cupo", id: "main") {
            RootView(windowSize: options.windowSize, isBackground: options.isBackground)
                .environment(model)
                .environment(router)
                .environment(aiRewire)
                .environment(\.cupoMotionEnabled, options.isMotionEnabled)
        }
        // The scene is created at the size `--window-size` asks for, so the window never has to be resized after it appears.
        .defaultSize(width: options.windowSize?.width ?? 1080, height: options.windowSize?.height ?? 720)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .commands {
            CupoCommands(model: model, router: router, aiRewire: aiRewire)
        }

        MenuBarExtra {
            MenuBarContentView()
                .environment(model)
                .environment(router)
                .environment(aiRewire)
                .environment(\.cupoMotionEnabled, options.isMotionEnabled)
        } label: {
            MenuBarLabelView()
                .environment(model)
                .environment(router)
                .background {
                    MainWindowOpener(isBackground: options.isBackground)
                }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(model)
                .environment(router)
                .environment(aiRewire)
                .environment(\.cupoMotionEnabled, options.isMotionEnabled)
        }
    }

    /// Writes each argument problem to standard error. The app still starts with the options that were valid.
    private static func reportProblems(_ problems: [String]) {
        for problem in problems {
            FileHandle.standardError.write(Data("Cupo: \(problem)\n".utf8))
        }
    }
}
