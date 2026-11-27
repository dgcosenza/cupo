import Foundation
import CupoCore

/// Maps the body of `GET https://api.github.com/copilot_internal/user` (HTTP 200) to a `ProviderReading`: one monthly window
/// for each allowance that limits something, the plan and the login. Pure: no I/O, so the mapping is tested on its own.
enum GitHubCopilotUsageMapper {
    /// The reading of the body. Throws `invalidResponse` when the body is not a JSON object with an allowance list. An
    /// allowance without a usage figure is left out. When no allowance limits anything, the plan has no windows and one
    /// fact says whether its allowances are unlimited or absent.
    static func reading(fromBody body: Data) throws -> ProviderReading {
        let document = try parseObject(body)
        guard let snapshots = document["quota_snapshots"].objectValue else {
            throw ProviderError.invalidResponse(GitHubCopilotMessage.unreadable)
        }
        let allowances = orderedAllowances(in: snapshots)
        let reset = GitHubCopilotReset(document: document)
        let windows = allowances.compactMap { GitHubCopilotAllowance.window(for: $0, reset: reset) }
        let limitsSomething = allowances.contains { $0.limits }
        return ProviderReading(
            windows: windows,
            planName: GitHubCopilotPlan.name(in: document),
            accountLabel: document["login"].nonBlankText,
            facts: limitsSomething ? [] : [allowancesFact(allowances)],
            source: .liveAPI
        )
    }

    /// The allowances in their order: the known ones in `GitHubCopilotAllowance.knownOrder`, then the others sorted by key.
    static func orderedAllowances(in snapshots: [String: JSONValue]) -> [GitHubCopilotAllowance] {
        let known = GitHubCopilotAllowance.knownOrder.filter { snapshots[$0] != nil }
        let others = snapshots.keys.filter { !GitHubCopilotAllowance.knownOrder.contains($0) }.sorted()
        return (known + others).map { GitHubCopilotAllowance(key: $0, entry: snapshots[$0] ?? .null) }
    }

    /// The one fact of a plan without a limited allowance: "Unlimited on this plan" when the plan has an allowance that it
    /// does not limit, otherwise "None on this plan".
    private static func allowancesFact(_ allowances: [GitHubCopilotAllowance]) -> UsageFact {
        let hasUnlimited = allowances.contains { $0.unlimited }
        return UsageFact(
            label: GitHubCopilotMessage.allowancesLabel,
            value: hasUnlimited ? GitHubCopilotMessage.unlimitedOnThisPlan : GitHubCopilotMessage.noneOnThisPlan
        )
    }

    /// The document as a JSON object. Text that is not JSON, and JSON that is not an object, is an unreadable answer.
    private static func parseObject(_ body: Data) throws -> JSONValue {
        let document: JSONValue
        do {
            document = try JSONValue.parse(body)
        } catch {
            throw ProviderError.invalidResponse(GitHubCopilotMessage.unreadable)
        }
        guard document.objectValue != nil else {
            throw ProviderError.invalidResponse(GitHubCopilotMessage.unreadable)
        }
        return document
    }
}
