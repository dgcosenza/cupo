import Foundation
import Testing
import ServiceManagement
@testable import CupoUI

@Suite("Open at login state and notes")
struct LoginItemTests {
    @Test("The system’s registration statuses map onto the states the switch shows")
    func statusMapping() {
        #expect(LoginItemState(status: .enabled) == .on)
        #expect(LoginItemState(status: .notRegistered) == .off)
        #expect(LoginItemState(status: .requiresApproval) == .needsApproval)
        #expect(LoginItemState(status: .notFound) == .notFound)
    }

    @Test("The switch can change the registration unless the copy cannot register at all")
    func allowsChange() {
        #expect(LoginItemState.on.allowsChange)
        #expect(LoginItemState.off.allowsChange)
        #expect(LoginItemState.needsApproval.allowsChange)
        #expect(!LoginItemState.notInstalledApp.allowsChange)
        #expect(!LoginItemState.notFound.allowsChange)
    }

    @Test("A working switch shows no note")
    func noNoteWhenWorking() {
        #expect(LoginItemFeedback.notice(for: .on, failed: false) == nil)
        #expect(LoginItemFeedback.notice(for: .off, failed: false) == nil)
    }

    @Test("A registration waiting for approval asks the user to allow it")
    func needsApprovalNote() {
        let notice = LoginItemFeedback.notice(for: .needsApproval, failed: false)
        #expect(notice?.text == "Allow Cupo under Login Items in System Settings to start it at login.")
        #expect(notice?.needsAttention == true)
    }

    @Test("A copy that is not an installed app explains why the switch is unavailable")
    func notInstalledNote() {
        let notice = LoginItemFeedback.notice(for: .notInstalledApp, failed: false)
        #expect(notice?.text == "Available when Cupo runs as an installed app.")
        #expect(notice?.needsAttention == false)
    }

    @Test("A login item the system does not know explains how to fix it")
    func notFoundNote() {
        let notice = LoginItemFeedback.notice(for: .notFound, failed: false)
        #expect(notice?.text == "macOS has no record of Cupo’s login item. Reinstall Cupo to fix it.")
        #expect(notice?.needsAttention == true)
    }

    @Test("Demo mode says it leaves login items alone, whatever the system reports, and that is no attention item")
    func demoNote() {
        for state in [LoginItemState.on, .off, .needsApproval, .notFound, .notInstalledApp] {
            let notice = LoginItemFeedback.notice(for: state, failed: false, isDemo: true)
            #expect(notice?.text == "Demo mode leaves login items alone.")
            #expect(notice?.needsAttention == false)
        }
    }

    @Test("A live app’s notes are unchanged by the demo rule")
    func demoRuleLeavesLiveNotesAlone() {
        #expect(LoginItemFeedback.notice(for: .on, failed: false, isDemo: false) == nil)
        #expect(LoginItemFeedback.notice(for: .needsApproval, failed: false, isDemo: false)?.needsAttention == true)
    }

    @Test("A failed change is reported in plain words whatever the state")
    func failureNote() {
        for state in [LoginItemState.on, .off, .needsApproval] {
            let notice = LoginItemFeedback.notice(for: state, failed: true)
            #expect(notice?.text == "Cupo could not change this setting. Try again, or allow Cupo under Login Items in System Settings.")
            #expect(notice?.needsAttention == true)
        }
    }

    @Test("Ad-hoc bundles where SMAppService reports .notFound stay toggleable via LaunchAgent fallback")
    func resolveStateHandlesLaunchAgentFallback() {
        // Outside an .app bundle, Open at Login remains unavailable even if a plist exists.
        #expect(LoginItemService.resolveState(isRunningAsApp: false, smStatus: .notFound, launchAgentInstalled: false) == .notInstalledApp)
        #expect(LoginItemService.resolveState(isRunningAsApp: false, smStatus: .notFound, launchAgentInstalled: true) == .notInstalledApp)

        // Ad-hoc .app bundle with .notFound and no plist -> .off, allowsChange == true, zero warning notice.
        let offState = LoginItemService.resolveState(isRunningAsApp: true, smStatus: .notFound, launchAgentInstalled: false)
        #expect(offState == .off)
        #expect(offState.allowsChange)
        #expect(LoginItemFeedback.notice(for: offState, failed: false) == nil)

        // Ad-hoc .app bundle with .notFound and installed plist -> .on, allowsChange == true, zero warning notice.
        let onState = LoginItemService.resolveState(isRunningAsApp: true, smStatus: .notFound, launchAgentInstalled: true)
        #expect(onState == .on)
        #expect(onState.allowsChange)
        #expect(LoginItemFeedback.notice(for: onState, failed: false) == nil)

        // Developer-ID signed statuses pass through when no fallback plist is installed.
        #expect(LoginItemService.resolveState(isRunningAsApp: true, smStatus: .enabled, launchAgentInstalled: false) == .on)
        #expect(LoginItemService.resolveState(isRunningAsApp: true, smStatus: .notRegistered, launchAgentInstalled: false) == .off)
        #expect(LoginItemService.resolveState(isRunningAsApp: true, smStatus: .requiresApproval, launchAgentInstalled: false) == .needsApproval)
    }

    @Test("LaunchAgent fallback plist writes atomically with valid XML fields and removes cleanly")
    func launchAgentWriteReadAndRemove() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-login-item-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let plistURL = tmpDir
            .appendingPathComponent("LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(LoginItemService.launchAgentLabel).plist")

        #expect(!LoginItemService.launchAgentInstalled(at: plistURL))

        try LoginItemService.writeLaunchAgent(appBundlePath: "/Applications/Cupo.app", to: plistURL)
        #expect(LoginItemService.launchAgentInstalled(at: plistURL))

        let data = try Data(contentsOf: plistURL)
        var format = PropertyListSerialization.PropertyListFormat.binary
        let parsed = try PropertyListSerialization.propertyList(from: data, options: [], format: &format) as? [String: Any]
        #expect(format == .xml)
        #expect(parsed?["Label"] as? String == "net.fnxlabs.cupo.login")
        #expect(parsed?["ProgramArguments"] as? [String] == ["/usr/bin/open", "-a", "/Applications/Cupo.app"])
        #expect(parsed?["RunAtLoad"] as? Bool == true)
        #expect(parsed?["ProcessType"] as? String == "Interactive")
        #expect(parsed?["LimitLoadToSessionType"] as? String == "Aqua")

        let attrs = try FileManager.default.attributesOfItem(atPath: plistURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(perms == 0o644)

        // Overwriting an existing plist works atomically too.
        try LoginItemService.writeLaunchAgent(appBundlePath: "/Applications/Cupo.app", to: plistURL)
        #expect(LoginItemService.launchAgentInstalled(at: plistURL))

        try LoginItemService.removeLaunchAgent(at: plistURL)
        #expect(!LoginItemService.launchAgentInstalled(at: plistURL))
        // Removing again when absent is a safe no-op.
        try LoginItemService.removeLaunchAgent(at: plistURL)
    }
}
