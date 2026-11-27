#if DEBUG
import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Self-test report")
struct SelfTestReportTests {
    private let passing = SelfTestStep(step: "1 Overview", status: .passed, detail: "12 cards.")
    private let failing = SelfTestStep(step: "5 Update Usage", status: .failed, detail: "No save.")
    private let inconclusive = SelfTestStep(step: "3 Selecting", status: .inconclusive,
                                            detail: "Could not run undisturbed: the focus was held by “Gemini”.")

    @Test("The JSON report is an array of objects with the keys step, status and detail")
    func jsonShape() throws {
        let data = try SelfTestReport.json([passing, failing, inconclusive])
        let decoded = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        #expect(decoded?.count == 3)
        #expect(decoded?[0]["step"] as? String == "1 Overview")
        #expect(decoded?[0]["status"] as? String == "passed")
        #expect(decoded?[1]["status"] as? String == "failed")
        #expect(decoded?[2]["status"] as? String == "inconclusive")
        #expect(decoded?[1]["detail"] as? String == "No save.")
        #expect(decoded?.allSatisfy { Set($0.keys) == ["step", "status", "detail"] } == true)
    }

    @Test("The report round-trips through its own JSON")
    func roundTrip() throws {
        let data = try SelfTestReport.json([passing, failing, inconclusive])
        let steps = try JSONDecoder().decode([SelfTestStep].self, from: data)
        #expect(steps == [passing, failing, inconclusive])
    }

    @Test("The summary names the counts of passed, failed and inconclusive steps")
    func summaryCounts() {
        #expect(SelfTestReport.summary([passing, passing]) == "UI self-test: 2 passed, 0 failed, 0 inconclusive.")
        #expect(SelfTestReport.summary([passing, failing, passing]) == "UI self-test: 2 passed, 1 failed, 0 inconclusive.")
    }

    @Test("When the focus was held by another application, the summary names it")
    func summaryNamesTheFocusHolder() {
        let steps = [passing, inconclusive, inconclusive]
        #expect(SelfTestReport.summary(steps, focusHolders: ["Gemini", "Gemini"])
            == "UI self-test: 1 passed, 0 failed, 2 inconclusive (focus was held by “Gemini”).")
        #expect(SelfTestReport.summary(steps, focusHolders: ["Gemini", "Safari"])
            == "UI self-test: 1 passed, 0 failed, 2 inconclusive (focus was held by “Gemini”, “Safari”).")
    }

    @Test("The exit status is 0 only when every step passed")
    func exitStatusWhenAllPass() {
        #expect(SelfTestReport.exitStatus([passing, passing]) == 0)
    }

    @Test("The exit status is 1 when any step failed, even beside inconclusive ones")
    func exitStatusWhenSomeFailed() {
        #expect(SelfTestReport.exitStatus([passing, failing]) == 1)
        #expect(SelfTestReport.exitStatus([failing]) == 1)
        #expect(SelfTestReport.exitStatus([failing, inconclusive]) == 1)
    }

    @Test("The exit status is 3 when no step failed but some were inconclusive")
    func exitStatusWhenOnlyInconclusive() {
        #expect(SelfTestReport.exitStatus([passing, inconclusive]) == 3)
    }

    @Test("A run with no steps has not passed")
    func emptyRunFails() {
        #expect(SelfTestReport.exitStatus([]) == 1)
        #expect(SelfTestReport.summary([]) == "UI self-test: 0 passed, 0 failed, 0 inconclusive.")
    }

    @Test("Each failed step is listed as FAILED and each inconclusive one as INCONCLUSIVE, and passing steps are not")
    func failureLines() {
        #expect(SelfTestReport.failureLines([passing, failing, inconclusive]) == [
            "FAILED 5 Update Usage: No save.",
            "INCONCLUSIVE 3 Selecting: Could not run undisturbed: the focus was held by “Gemini”.",
        ])
        #expect(SelfTestReport.failureLines([passing]).isEmpty)
    }

    @Test("The outcome helpers carry their status and detail")
    func outcomes() {
        #expect(SelfTestOutcome.pass("Seen.") == SelfTestOutcome(status: .passed, detail: "Seen."))
        #expect(SelfTestOutcome.fail("Missing.") == SelfTestOutcome(status: .failed, detail: "Missing."))
        #expect(SelfTestOutcome.inconclusive("Away.") == SelfTestOutcome(status: .inconclusive, detail: "Away."))
    }
}
#endif
