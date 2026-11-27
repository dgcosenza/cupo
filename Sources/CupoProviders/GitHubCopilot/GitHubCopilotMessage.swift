import Foundation

/// Every sentence the GitHub Copilot provider shows to the user. Each is built with `String(localized:)`, so a translation
/// can replace it. None of them interpolates a response body, a header or the token.
enum GitHubCopilotMessage {
    /// The detection sentence of an installed GitHub CLI. It says when Cupo asks the CLI for the sign-in.
    static var detected: String {
        String(localized: "The GitHub CLI is installed. Cupo asks it for your sign-in when it reads Copilot.")
    }

    /// The sentence for a Mac without the GitHub CLI, at detection and when a read cannot start the tool.
    static var notInstalled: String {
        String(localized: "The GitHub CLI is not installed on this Mac.")
    }

    /// The sentence for an account that GitHub does not give Copilot access (HTTP 403 or 404).
    static var noCopilotAccess: String {
        String(localized: "This GitHub account has no Copilot access.")
    }

    /// The sentence for a server error or an outage.
    static var temporarilyUnavailable: String {
        String(localized: "GitHub Copilot is temporarily unavailable.")
    }

    /// The sentence for an answer that is not the allowance document Cupo reads.
    static var unreadable: String {
        String(localized: "GitHub sent a response Cupo could not read.")
    }

    /// The sentence for a status code the provider does not expect.
    static func unexpectedStatus(_ status: Int) -> String {
        String(localized: "GitHub answered with an unexpected status (HTTP \(status)).")
    }

    /// The label of the fact that says what a plan without a limited allowance has.
    static var allowancesLabel: String {
        String(localized: "Allowances")
    }

    /// The value of that fact when the plan has an allowance that it does not limit.
    static var unlimitedOnThisPlan: String {
        String(localized: "Unlimited on this plan")
    }

    /// The value of that fact when the plan has no allowance to show.
    static var noneOnThisPlan: String {
        String(localized: "None on this plan")
    }
}
