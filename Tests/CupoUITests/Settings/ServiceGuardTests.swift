import AppKit
import Foundation
import Testing
@testable import CupoUI

@Suite("Installed-app guard and Dock icon policy")
struct ServiceGuardTests {
    @Test("Only a path that names an application bundle counts as an installed app")
    func appBundleDetection() {
        #expect(AppBundle.isAppBundle(URL(fileURLWithPath: "/Applications/Cupo.app")))
        #expect(AppBundle.isAppBundle(URL(fileURLWithPath: "/Users/tester/Applications/Cupo.app")))
        #expect(!AppBundle.isAppBundle(URL(fileURLWithPath: "/Applications/Cupo.app/Contents/MacOS/Cupo")))
        #expect(!AppBundle.isAppBundle(URL(fileURLWithPath: "/Users/tester/Downloads/Cupo/.build/debug/Cupo")))
        #expect(!AppBundle.isAppBundle(URL(fileURLWithPath: "/tmp/Cupo.app.backup")))
    }

    @Test("The Dock icon setting chooses a regular or a menu-bar-only activation policy")
    func activationPolicy() {
        #expect(DockIconService.activationPolicy(showDockIcon: true) == .regular)
        #expect(DockIconService.activationPolicy(showDockIcon: false) == .accessory)
    }
}
