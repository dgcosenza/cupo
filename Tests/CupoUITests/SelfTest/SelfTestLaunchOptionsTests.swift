#if DEBUG
import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Self-test launch options")
struct SelfTestLaunchOptionsTests {
    private func parse(_ arguments: [String]) -> LaunchOptions {
        LaunchOptions.parse(arguments: arguments, environment: [:])
    }

    @Test("--ui-selftest with --demo runs the self-test")
    func runsWithDemo() {
        let options = parse(["--demo", "--ui-selftest"])
        #expect(options.runsUISelfTest)
        #expect(options.problems.isEmpty)
    }

    @Test("--ui-selftest without --demo is refused, so that no real account is used")
    func refusedWithoutDemo() {
        let options = parse(["--ui-selftest"])
        #expect(options.runsUISelfTest == false)
        #expect(options.problems == ["--ui-selftest runs only with --demo, so that no real account is used."])
    }

    @Test("The order of --demo and --ui-selftest does not matter")
    func orderIrrelevant() {
        #expect(parse(["--ui-selftest", "--demo"]).runsUISelfTest)
    }

    @Test("--selftest-report takes a path, and a leading tilde is expanded")
    func reportPath() {
        #expect(parse(["--selftest-report", "/tmp/report.json"]).selfTestReportPath == "/tmp/report.json")
        let tilde = parse(["--selftest-report", "~/report.json"]).selfTestReportPath
        #expect(tilde?.hasPrefix("~") == false)
        #expect(tilde?.hasSuffix("/report.json") == true)
    }

    @Test("A --selftest-report with no path is reported and ignored")
    func reportNeedsPath() {
        let options = parse(["--demo", "--ui-selftest", "--selftest-report"])
        #expect(options.selfTestReportPath == nil)
        #expect(options.problems == ["--selftest-report needs a file path."])
    }

    @Test("Without the flags the self-test is off and no report is named")
    func defaults() {
        let options = parse(["--demo"])
        #expect(options.runsUISelfTest == false)
        #expect(options.selfTestReportPath == nil)
    }
}
#endif
