import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// The existence check asks `security` for the item without its secret, and reads only the exit status (F7).
@Suite struct LiveKeychainPresenceTests {
    private let service = "Claude Code-credentials"
    private let unreadable = ProviderError.needsAuthentication(
        "The keychain item could not be read. Unlock your keychain and try again."
    )

    @Test func theCheckNeverAsksForTheSecret() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 0) }

        _ = try await LiveKeychainAccess(processes: processes).hasGenericPassword(service: service, account: nil)

        let invocation = try #require(processes.invocations.first)
        #expect(invocation.executable == URL(fileURLWithPath: "/usr/bin/security"))
        #expect(invocation.arguments == ["find-generic-password", "-s", service])
        #expect(!invocation.arguments.contains("-w"))
    }

    @Test func anAccountIsPassedWhenGiven() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 0) }

        _ = try await LiveKeychainAccess(processes: processes).hasGenericPassword(service: service, account: "me")

        #expect(processes.invocations.first?.arguments == ["find-generic-password", "-s", service, "-a", "me"])
    }

    @Test func exitStatusZeroMeansTheItemExists() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 0, stdout: Data("attributes only\n".utf8)) }

        let present = try await LiveKeychainAccess(processes: processes).hasGenericPassword(service: service, account: nil)

        #expect(present)
    }

    @Test func exitStatus44MeansTheItemIsAbsent() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 44) }

        let present = try await LiveKeychainAccess(processes: processes).hasGenericPassword(service: service, account: nil)

        #expect(!present)
    }

    @Test func anyOtherStatusCannotBeAnsweredAndThrows() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 1) }

        do {
            _ = try await LiveKeychainAccess(processes: processes).hasGenericPassword(service: service, account: nil)
            Issue.record("an unanswerable check returned an answer")
        } catch let error as ProviderError {
            #expect(error == unreadable)
        }
    }

    @Test func aLaunchFailureOrTimeoutCannotBeAnsweredAndThrows() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in throw ProviderError.network("security did not finish in time.") }

        do {
            _ = try await LiveKeychainAccess(processes: processes).hasGenericPassword(service: service, account: nil)
            Issue.record("a timed out check returned an answer")
        } catch let error as ProviderError {
            #expect(error == unreadable)
        }
    }

    @Test func theFakeKeychainAnswersPresenceWithoutCountingItAsASecretRead() async throws {
        let keychain = FakeKeychain()
        keychain.setItem(service: service, secret: "hidden")

        let present = try await keychain.hasGenericPassword(service: service, account: nil)

        #expect(present)
        #expect(keychain.secretReadCount == 0)
        #expect(keychain.lookupCount == 1)
    }
}
