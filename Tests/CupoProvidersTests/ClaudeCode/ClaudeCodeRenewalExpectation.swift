import Foundation

/// The exact command line Cupo uses to make the Claude CLI renew its own session, written out here
/// independently of the provider’s constant so a change to either is caught.
enum ClaudeCodeRenewalExpectation {
    static let arguments = ["-p", "/usage", "--output-format", "json", "--max-turns", "1", "--no-session-persistence"]
}
