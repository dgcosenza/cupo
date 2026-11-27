import Testing
import CupoCore
@testable import CupoUI

@MainActor
@Suite("The Agents on This Mac sheet: its launch route and its sheet state")
struct ScanRouteTests {
    @Test("--show scan selects the scan route, and reports no problem")
    func launchRoute() {
        let options = LaunchOptions.parse(arguments: ["--demo", "--show", "scan"], environment: [:])
        #expect(options.route == .scan)
        #expect(options.problems.isEmpty)
    }

    @Test("Applying the scan route opens the scan sheet, which then counts as an open sheet")
    func applyOpensTheSheet() {
        let router = AppRouter()
        router.apply(.scan, accounts: [], hasCompletedOnboarding: true)
        #expect(router.isScanPresented)
        #expect(router.isSheetPresented)
        #expect(router.editor == nil)
    }

    @Test("Presenting the scan sheet leaves the editor closed, and closing it leaves no sheet open")
    func presentAndClose() {
        let router = AppRouter()
        router.presentScan()
        #expect(router.editor == nil)
        #expect(router.isSheetPresented)
        router.isScanPresented = false
        #expect(router.isSheetPresented == false)
    }
}
