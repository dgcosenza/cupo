import AppKit
import SwiftUI
import CupoCore
import CupoUI

/// The parts of the app that the scenes cannot do: keep running without a window, refresh when the Mac wakes, apply the
/// Dock icon and appearance, and open the preview windows that the visual checks request.
///
/// SwiftUI owns the delegate instance and exposes it through a proxy, so `NSApp.delegate` is not this class. The launch
/// wiring is therefore static and called directly by `CupoApp`; only the protocol method that SwiftUI forwards is an
/// instance method.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The wake observer, kept for the life of the app.
    @MainActor private static var wakeObserver: NSObjectProtocol?
    /// The sleep observer, kept for the life of the app.
    @MainActor private static var sleepObserver: NSObjectProtocol?
    /// The preview windows are kept here so that AppKit does not release them while they are open.
    @MainActor private static var previewWindows: [NSWindow] = []
    /// Keeps the Dock icon’s badge current. Kept for the life of the app, because the controller stops when it is released.
    @MainActor private static var dockBadge: DockBadgeController?
    /// The model that a quit saves before it ends. Set once the saved state has loaded; a quit earlier has nothing to save.
    @MainActor private static var terminationModel: AppModel?
    /// `true` when the app runs with `--background`. Every path that would activate the app or bring a window forward
    /// checks it, so a visual check never takes the focus from the person at the Mac.
    @MainActor private static var runsInBackground = false
    /// `false` under `--motion off`. The preview windows take it, as the scenes do, so they show settled frames too.
    @MainActor private static var motionEnabled = true

    /// Records the `--background` and `--motion` launch flags. With `--background` the app starts as an accessory: no Dock icon
    /// and no menu bar takeover. Called before any window is shown. A foreground launch keeps the Dock setting that `didLoad`
    /// applies later.
    @MainActor
    static func applyLaunch(_ options: LaunchOptions) {
        runsInBackground = options.isBackground
        motionEnabled = options.isMotionEnabled
        guard options.isBackground else { return }
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Lets the model save what it has not saved yet before the app quits: the quit waits for `prepareForTermination()` for
    /// at most two seconds (see `QuitFlush`), then goes ahead. A quit before the model exists has nothing to save.
    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = Self.terminationModel else { return .terminateNow }
        QuitFlush.run(
            work: { await model.prepareForTermination() },
            reply: { sender.reply(toApplicationShouldTerminate: true) }
        )
        return .terminateLater
    }

    /// Applies the `--appearance` override. Called before any window is shown.
    @MainActor
    static func applyAppearance(_ appearance: LaunchOptions.Appearance?) {
        switch appearance {
        case .light:
            AppearanceService.apply(.light)
        case .dark:
            AppearanceService.apply(.dark)
        case nil:
            break
        }
    }

    /// Called once the model has loaded its saved state and the launch route has been applied. Sets the Dock icon from
    /// the saved setting, makes the app active so that its windows are key, starts reacting to wake, and opens the
    /// preview window that the route asks for.
    @MainActor
    static func didLoad(model: AppModel, router: AppRouter, aiRewire: AIRewireAction, options: LaunchOptions) {
        terminationModel = model
        // The saved appearance applies to every window. `--appearance` is a visual-check override, so it wins while it is set.
        if options.appearance == nil {
            AppearanceService.apply(model.settings.appearance)
        }
        if !runsInBackground {
            DockIconService.apply(showDockIcon: model.settings.showDockIcon)
            NSApp.activate()
        }
        startDockBadge(model)
        observeWake(model)
        observeSleep(model)
        openPreviewWindow(for: options.route, model: model, router: router, aiRewire: aiRewire)
        #if DEBUG
        if options.runsUISelfTest {
            UISelfTest.start(model: model, router: router, reportPath: options.selfTestReportPath) { route in
                openPreviewWindow(for: route, model: model, router: router, aiRewire: aiRewire)
            }
        }
        if let seconds = options.soakSeconds {
            SoakRun.start(model: model, router: router, seconds: seconds)
        }
        #endif
    }

    /// Starts the Dock badge once. Demo mode runs it too: its badge follows the same setting, which is off by default.
    @MainActor
    private static func startDockBadge(_ model: AppModel) {
        guard dockBadge == nil else { return }
        let badge = DockBadgeController(model: model)
        badge.start()
        dockBadge = badge
    }

    /// Refreshes the agents after the Mac wakes. Registered once.
    @MainActor
    private static func observeWake(_ model: AppModel) {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                await model.handleWake()
            }
        }
    }

    /// Cancels in-flight refreshes before sleep so they do not resume stale after wake.
    @MainActor
    private static func observeSleep(_ model: AppModel) {
        guard sleepObserver == nil else { return }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                model.handleSleep()
            }
        }
    }

    /// Opens the window for a route that the main window cannot show: Settings, the menu bar popover or the gallery.
    @MainActor
    private static func openPreviewWindow(for route: LaunchOptions.Route, model: AppModel, router: AppRouter,
                                          aiRewire: AIRewireAction) {
        switch route {
        case .settings:
            present(SettingsView(), title: "Settings", model: model, router: router, aiRewire: aiRewire)
        case .menubar:
            present(MenuBarContentView(), title: "Menu Bar", model: model, router: router, aiRewire: aiRewire)
        case .gallery:
            // The gallery is taller than most screens, so it scrolls inside a window of a usable height.
            present(
                ScrollView { ComponentGallery() },
                title: "Component Gallery",
                contentSize: NSSize(width: 900, height: 1000),
                model: model,
                router: router,
                aiRewire: aiRewire
            )
        case .galleryMotion:
            present(
                ScrollView { ComponentGallery(section: .motion) },
                title: "Motion Gallery",
                contentSize: NSSize(width: 900, height: 760),
                model: model,
                router: router,
                aiRewire: aiRewire
            )
        case .overview, .agent, .add, .edit, .update, .welcome, .newAgents, .scan:
            break
        }
    }

    /// Hosts `content` in a plain window, with the model and router in its environment. The window is sized to
    /// `contentSize`, or to the content’s natural size, and never taller than the screen allows.
    @MainActor
    private static func present<Content: View>(
        _ content: Content,
        title: String,
        contentSize: NSSize? = nil,
        model: AppModel,
        router: AppRouter,
        aiRewire: AIRewireAction
    ) {
        let hosting = NSHostingView(rootView: content
            .environment(model)
            .environment(router)
            .environment(aiRewire)
            .environment(\.cupoMotionEnabled, motionEnabled))
        var size = contentSize ?? hosting.fittingSize
        if let visible = NSScreen.main?.visibleFrame {
            // Leaves room for the title bar and the menu bar above the window.
            size.height = min(size.height, visible.height - 80)
        }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.center()
        previewWindows.append(window)
        if runsInBackground {
            BackgroundWindow.placeBehind(window)
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }
}
