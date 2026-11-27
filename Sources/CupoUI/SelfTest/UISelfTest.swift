#if DEBUG
import AppKit
import CupoCore

/// The in-app interface self-test, started by `Cupo --demo --ui-selftest [--selftest-report <path>]`. It runs a scripted
/// scenario against the app's own windows and controls, writes the JSON report and one summary line. It exits with status 0
/// when every step passed, 1 when a step failed, and 3 when no step failed but some could not run undisturbed (the focus
/// was held by another application). The whole feature exists in debug builds only.
@MainActor
public enum UISelfTest {
    /// Runs the scenario once the launch has loaded the saved state. `openPreview` opens the preview window of a route.
    public static func start(model: AppModel, router: AppRouter, reportPath: String?,
                             openPreview: @escaping @MainActor (LaunchOptions.Route) -> Void) {
        let scenario = SelfTestScenario(model: model, router: router, openPreview: openPreview)
        Task { @MainActor in
            let steps = await scenario.run()
            finish(steps, focusHolders: scenario.focusHolders, reportPath: reportPath)
        }
    }

    /// Writes the report, lists the failed and inconclusive steps on standard error, prints the summary on standard output
    /// and exits.
    private static func finish(_ steps: [SelfTestStep], focusHolders: [String], reportPath: String?) -> Never {
        if let reportPath {
            do {
                try SelfTestReport.json(steps).write(to: URL(fileURLWithPath: reportPath), options: .atomic)
            } catch {
                write("Could not write the report to \(reportPath).\n", to: .standardError)
            }
        }
        for line in SelfTestReport.failureLines(steps) {
            write(line + "\n", to: .standardError)
        }
        write(SelfTestReport.summary(steps, focusHolders: focusHolders) + "\n", to: .standardOutput)
        exit(SelfTestReport.exitStatus(steps))
    }

    private static func write(_ text: String, to handle: FileHandle) {
        handle.write(Data(text.utf8))
    }
}
#endif
