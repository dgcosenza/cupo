#if DEBUG
import Foundation

/// How a step ended. A step that could not run undisturbed is `inconclusive`, which says nothing about the app; only a
/// step that ran and found a problem has `failed`.
public enum SelfTestStatus: String, Codable, Equatable, Sendable {
    case passed
    case failed
    case inconclusive
}

/// One step of the self-test as the JSON report holds it: its name, how it ended and what the check saw.
public struct SelfTestStep: Codable, Equatable, Sendable {
    public var step: String
    public var status: SelfTestStatus
    public var detail: String

    /// - Parameters:
    ///   - step: the name of the step, which starts with its number in the scenario.
    ///   - status: how the step ended.
    ///   - detail: what the step saw, or why it failed or could not run.
    public init(step: String, status: SelfTestStatus, detail: String) {
        self.step = step
        self.status = status
        self.detail = detail
    }
}

/// What one scenario step found: how it ended, and the detail that says what was seen or why it did not end as it should.
struct SelfTestOutcome: Equatable {
    let status: SelfTestStatus
    let detail: String

    /// A step that held, with what it saw.
    static func pass(_ detail: String) -> SelfTestOutcome {
        SelfTestOutcome(status: .passed, detail: detail)
    }

    /// A step that ran and did not hold, with why.
    static func fail(_ detail: String) -> SelfTestOutcome {
        SelfTestOutcome(status: .failed, detail: detail)
    }

    /// A step that could not run undisturbed, with what stopped it.
    static func inconclusive(_ detail: String) -> SelfTestOutcome {
        SelfTestOutcome(status: .inconclusive, detail: detail)
    }
}

/// The rules of the self-test report: the JSON array of the steps, the one-line summary and the exit status.
public enum SelfTestReport {
    /// The steps as a pretty-printed JSON array with sorted keys, each step an object with `step`, `status` and `detail`.
    public static func json(_ steps: [SelfTestStep]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(steps)
    }

    /// The one line written to standard output, such as "UI self-test: 8 passed, 0 failed, 2 inconclusive (focus was held
    /// by “Gemini”)." The holders are the applications that took the focus during the inconclusive steps, in the order seen.
    public static func summary(_ steps: [SelfTestStep], focusHolders: [String] = []) -> String {
        let counts = "UI self-test: \(count(.passed, in: steps)) passed, \(count(.failed, in: steps)) failed, "
            + "\(count(.inconclusive, in: steps)) inconclusive"
        guard !focusHolders.isEmpty else { return counts + "." }
        let names = uniqueInOrder(focusHolders).map { "“\($0)”" }.joined(separator: ", ")
        return counts + " (focus was held by \(names))."
    }

    /// The exit status: 1 when no step ran or any step failed; 3 when no step failed but some were inconclusive; 0 when every
    /// step passed.
    public static func exitStatus(_ steps: [SelfTestStep]) -> Int32 {
        guard !steps.isEmpty else { return 1 }
        if count(.failed, in: steps) > 0 { return 1 }
        if count(.inconclusive, in: steps) > 0 { return 3 }
        return 0
    }

    /// One line per failed step, and one per inconclusive step, naming it and saying why, for standard error. A failed step
    /// starts with `FAILED`, an inconclusive one with `INCONCLUSIVE`.
    public static func failureLines(_ steps: [SelfTestStep]) -> [String] {
        steps.compactMap { step in
            switch step.status {
            case .passed: return nil
            case .failed: return "FAILED \(step.step): \(step.detail)"
            case .inconclusive: return "INCONCLUSIVE \(step.step): \(step.detail)"
            }
        }
    }

    private static func count(_ status: SelfTestStatus, in steps: [SelfTestStep]) -> Int {
        steps.filter { $0.status == status }.count
    }

    /// The names without repeats, keeping the order of the first time each was seen.
    private static func uniqueInOrder(_ names: [String]) -> [String] {
        var seen: [String] = []
        for name in names where !seen.contains(name) {
            seen.append(name)
        }
        return seen
    }
}
#endif
