import Foundation
import CupoCore

/// The plan name of a Copilot account as the answer gives it: `copilot_plan` in sentence case, with "Free" after it when
/// the sign-in is a free one, which the `access_type_sku` names.
enum GitHubCopilotPlan {
    /// The plan name, or `nil` when the answer names neither a plan nor a free sign-in.
    static func name(in document: JSONValue) -> String? {
        let plan = document["copilot_plan"].nonBlankText.map(sentenceCase)
        let isFree = (document["access_type_sku"].stringValue ?? "").lowercased().contains("free")
        switch (plan, isFree) {
        case (let name?, true):
            return name + " " + String(localized: "Free")
        case (let name?, false):
            return name
        case (nil, true):
            return String(localized: "Free")
        case (nil, false):
            return nil
        }
    }

    /// The plan with underscores read as spaces and only its first letter capitalized: `individual` becomes `Individual`.
    private static func sentenceCase(_ plan: String) -> String {
        let spaced = plan.replacingOccurrences(of: "_", with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst().lowercased()
    }
}
