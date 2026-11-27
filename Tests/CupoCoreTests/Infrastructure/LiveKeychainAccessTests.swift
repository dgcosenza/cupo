import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// Records the timeout of each `run` call and answers with a fixed successful output.
private final class TimeoutRecorder: ProcessRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [TimeInterval] = []

    var timeouts: [TimeInterval] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func locate(_ tool: String) -> URL? { nil }

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        record(timeout)
        return ProcessOutput(exitCode: 0, stdout: Data("placeholder\n".utf8))
    }

    private func record(_ timeout: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(timeout)
    }

    func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        []
    }
}

/// A runner whose every `run` call fails with the given error, to simulate failures of the launch itself.
private final class ThrowingRunner: ProcessRunner, @unchecked Sendable {
    private let error: any Error

    init(error: any Error) {
        self.error = error
    }

    func locate(_ tool: String) -> URL? { nil }

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        throw error
    }

    func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        []
    }
}

@Suite struct LiveKeychainAccessTests {
    private let securityPath = URL(fileURLWithPath: "/usr/bin/security")
    private let unreadable = "The keychain item could not be read. Unlock your keychain and try again."

    /// Asserts that the lookup fails with `needsAuthentication` carrying the unreadable-item sentence.
    private func expectUnreadable(_ processes: any ProcessRunner) async {
        do {
            _ = try await LiveKeychainAccess(processes: processes).genericPassword(service: "svc", account: nil)
            Issue.record("the lookup returned normally")
        } catch let error as ProviderError {
            #expect(error == .needsAuthentication(unreadable))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func returnsTheSecretWithoutItsTrailingNewline() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in
            ProcessOutput(exitCode: 0, stdout: Data("test-secret-value\n".utf8))
        }
        let secret = try await LiveKeychainAccess(processes: processes)
            .genericPassword(service: "Claude Code-credentials", account: nil)
        #expect(secret == Data("test-secret-value".utf8))
    }

    @Test func secretWithoutATrailingNewlineIsReturnedUnchanged() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 0, stdout: Data("no-newline".utf8)) }
        let secret = try await LiveKeychainAccess(processes: processes).genericPassword(service: "svc", account: nil)
        #expect(secret == Data("no-newline".utf8))
    }

    @Test func anEmptySecretIsEmptyDataNotNil() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 0, stdout: Data("\n".utf8)) }
        let secret = try await LiveKeychainAccess(processes: processes).genericPassword(service: "svc", account: nil)
        #expect(secret == Data())
    }

    @Test func runsSecurityWithTheServiceAndNoAccountFlag() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 0, stdout: Data("s\n".utf8)) }
        _ = try await LiveKeychainAccess(processes: processes)
            .genericPassword(service: "Claude Code-credentials", account: nil)
        #expect(processes.invocations == [
            FakeProcessRunner.Invocation(
                executable: securityPath,
                arguments: ["find-generic-password", "-s", "Claude Code-credentials", "-w"],
                stdinLines: []
            ),
        ])
    }

    @Test func addsTheAccountFlagWhenAnAccountIsGiven() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 0, stdout: Data("s\n".utf8)) }
        _ = try await LiveKeychainAccess(processes: processes).genericPassword(service: "svc", account: "acct")
        #expect(processes.invocations.first?.arguments == ["find-generic-password", "-s", "svc", "-a", "acct", "-w"])
    }

    @Test func usesATenSecondTimeout() async throws {
        let recorder = TimeoutRecorder()
        _ = try await LiveKeychainAccess(processes: recorder).genericPassword(service: "svc", account: nil)
        #expect(recorder.timeouts == [10])
    }

    @Test func exitCode44MeansTheItemDoesNotExist() async throws {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 44) }
        let secret = try await LiveKeychainAccess(processes: processes).genericPassword(service: "absent", account: nil)
        #expect(secret == nil)
    }

    @Test(arguments: [Int32(1), 36, 128, 255])
    func otherExitCodesMeanTheItemCannotBeRead(exitCode: Int32) async {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: exitCode) }
        await expectUnreadable(processes)
    }

    @Test func aTimeoutCausedByAnUnansweredPromptNeedsAuthentication() async {
        let processes = FakeProcessRunner()
        processes.onRun(tool: "security") { _, _ in
            throw ProviderError.network("security did not finish in time.")
        }
        await expectUnreadable(processes)
    }

    @Test func aMissingSecurityToolNeedsAuthentication() async {
        await expectUnreadable(ThrowingRunner(error: ProviderError.notInstalled("security could not be started.")))
    }

    @Test func aLaunchFailureOfAnyKindNeedsAuthentication() async {
        await expectUnreadable(FakeProcessRunner())
    }

    @Test func cancellationIsNotReportedAsAKeychainFailure() async {
        let client = LiveKeychainAccess(processes: ThrowingRunner(error: CancellationError()))
        do {
            _ = try await client.genericPassword(service: "svc", account: nil)
            Issue.record("the lookup returned normally")
        } catch is CancellationError {
            // Expected.
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
