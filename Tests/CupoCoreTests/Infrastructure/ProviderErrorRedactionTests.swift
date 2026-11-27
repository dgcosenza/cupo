import Testing
@testable import CupoCore

/// The last line of defence for provider sentences: a message that accidentally carries a credential must not show it
/// in the interface or in a snapshot status. The values below are invented.
@Suite struct ProviderErrorRedactionTests {
    @Test func aCredentialInAMessageIsMaskedInTheErrorAndInItsStatus() {
        let key = "sk-fake-1234567890"
        let error = ProviderError.invalidResponse("The provider sent a response Cupo could not read. \(key)")
        #expect(!error.message.contains(key))
        #expect(error.message.contains("[REDACTED]"))
        guard case .invalidResponse = error else {
            Issue.record("the error case changed")
            return
        }
        let status = SnapshotStatus(error)
        #expect(status.message?.contains(key) == false)
        #expect(status.message == error.message)
    }

    @Test func ordinaryProviderMessagesAreNotAltered() {
        let messages = [
            "The request timed out.",
            "Codex answered with an unexpected status (HTTP 500).",
            "Claude Code is signed out. Open Claude Code to sign in.",
            "The provider asked Cupo to wait 120 seconds before retrying.",
        ]
        for message in messages {
            #expect(ProviderError.network(message).message == message)
        }
    }
}
