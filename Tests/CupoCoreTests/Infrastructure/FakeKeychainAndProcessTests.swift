import Foundation
import Testing
import CupoCore
import CupoTestSupport

@Suite struct FakeKeychainTests {
    private let service = "Claude Code-credentials"

    @Test func lookupWithAnAccountMatchesOnlyThatAccount() async throws {
        let keychain = FakeKeychain()
        keychain.setItem(service: service, account: "alice", secret: "fake-secret-alice")
        keychain.setItem(service: service, account: "bob", secret: "fake-secret-bob")
        let observed1 = try await keychain.genericPassword(service: service, account: "bob")
        #expect(observed1 == Data("fake-secret-bob".utf8))
        let observed2 = try await keychain.genericPassword(service: service, account: "carol")
        #expect(observed2 == nil)
    }

    @Test func lookupWithoutAnAccountMatchesTheServiceWhateverItsAccount() async throws {
        let keychain = FakeKeychain()
        keychain.setItem(service: "svc", account: "only", secret: "fake-secret")
        let observed3 = try await keychain.genericPassword(service: "svc", account: nil)
        #expect(observed3 == Data("fake-secret".utf8))
        let observed4 = try await keychain.genericPassword(service: "other", account: nil)
        #expect(observed4 == nil)
    }

    @Test func itemStoredWithoutAnAccountIsNotFoundByAnAccountLookup() async throws {
        let keychain = FakeKeychain()
        keychain.setItem(service: "svc", secret: "fake-secret")
        let observed5 = try await keychain.genericPassword(service: "svc", account: "x")
        #expect(observed5 == nil)
        let observed6 = try await keychain.genericPassword(service: "svc", account: nil)
        #expect(observed6 == Data("fake-secret".utf8))
    }

    @Test func setItemReplacesAnItemWithTheSameIdentity() async throws {
        let keychain = FakeKeychain()
        keychain.setItem(service: "svc", account: "a", secret: "old")
        keychain.setItem(service: "svc", account: "a", secret: "new")
        let observed7 = try await keychain.genericPassword(service: "svc", account: "a")
        #expect(observed7 == Data("new".utf8))
    }

    @Test func everyLookupThrowsWhileAnErrorIsSetAndAllAreCounted() async throws {
        let keychain = FakeKeychain()
        keychain.setItem(service: "svc", secret: "fake-secret")
        keychain.error = .needsAuthentication("Unlock the keychain.")
        do {
            _ = try await keychain.genericPassword(service: "svc", account: nil)
            Issue.record("a lookup succeeded while an error was set")
        } catch let error as ProviderError {
            #expect(error == .needsAuthentication("Unlock the keychain."))
        }
        #expect(keychain.lookupCount == 1)

        keychain.error = nil
        let observed8 = try await keychain.genericPassword(service: "svc", account: nil)
        #expect(observed8 == Data("fake-secret".utf8))
        #expect(keychain.lookupCount == 2)
    }

    @Test func concurrentLookupsAreAllAnsweredAndCounted() async throws {
        let keychain = FakeKeychain()
        keychain.setItem(service: "svc", secret: "fake-secret")
        try await withThrowingTaskGroup(of: Data?.self) { group in
            for _ in 0..<50 {
                group.addTask {
                    try await keychain.genericPassword(service: "svc", account: nil)
                }
            }
            var answered = 0
            for try await secret in group where secret != nil {
                answered += 1
            }
            #expect(answered == 50)
        }
        #expect(keychain.lookupCount == 50)
    }

    @Test func lookupCountCountsEveryLookup() async throws {
        let keychain = FakeKeychain()
        #expect(keychain.lookupCount == 0)
        _ = try await keychain.genericPassword(service: "a", account: nil)
        _ = try await keychain.genericPassword(service: "b", account: "x")
        _ = try await keychain.genericPassword(service: "c", account: nil)
        #expect(keychain.lookupCount == 3)
    }
}

@Suite struct FakeProcessRunnerTests {
    private let securityPath = URL(fileURLWithPath: "/usr/bin/security")

    @Test func locateReturnsOnlyRegisteredTools() {
        let runner = FakeProcessRunner()
        runner.setTool("codex", at: URL(fileURLWithPath: "/opt/homebrew/bin/codex"))
        #expect(runner.locate("codex") == URL(fileURLWithPath: "/opt/homebrew/bin/codex"))
        #expect(runner.locate("grok") == nil)
    }

    @Test func runHandlerReceivesArgumentsAndStdinAndItsOutputIsReturned() async throws {
        let runner = FakeProcessRunner()
        runner.onRun(tool: "agy") { arguments, stdin in
            ProcessOutput(exitCode: 0, stdout: Data("\(arguments.joined(separator: " "))|\(stdin?.count ?? -1)".utf8))
        }
        let output = try await runner.run(
            executable: URL(fileURLWithPath: "/usr/local/bin/agy"),
            arguments: ["-p", "/usage"],
            stdin: Data("abc".utf8),
            timeout: 5
        )
        #expect(output.exitCode == 0)
        #expect(output.stdoutString == "-p /usage|3")
    }

    @Test func runWithoutStdinHandsTheHandlerNil() async throws {
        let runner = FakeProcessRunner()
        runner.onRun(tool: "agy") { _, stdin in
            ProcessOutput(exitCode: stdin == nil ? 0 : 1)
        }
        let output = try await runner.run(executable: URL(fileURLWithPath: "/usr/local/bin/agy"), arguments: [], stdin: nil, timeout: 5)
        #expect(output.exitCode == 0)
    }

    @Test func handlersAreMatchedOnTheLastPathComponent() async throws {
        let runner = FakeProcessRunner()
        runner.onRun(tool: "security") { _, _ in ProcessOutput(exitCode: 44) }
        let output = try await runner.run(executable: securityPath, arguments: ["x"], stdin: nil, timeout: 5)
        #expect(output.exitCode == 44)
    }

    @Test func aCallWithoutAHandlerFailsWithNotInstalledAndIsStillRecorded() async {
        let runner = FakeProcessRunner()
        do {
            _ = try await runner.run(executable: securityPath, arguments: ["x"], stdin: nil, timeout: 5)
            Issue.record("a call without a handler succeeded")
        } catch let error as ProviderError {
            guard case .notInstalled = error else {
                Issue.record("expected notInstalled, got \(error)")
                return
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(runner.invocations == [
            FakeProcessRunner.Invocation(executable: securityPath, arguments: ["x"], stdinLines: []),
        ])
    }

    @Test func runRecordsTheStdinDataAsLines() async throws {
        let runner = FakeProcessRunner()
        runner.onRun(tool: "cat") { _, stdin in ProcessOutput(exitCode: 0, stdout: stdin ?? Data()) }
        _ = try await runner.run(
            executable: URL(fileURLWithPath: "/bin/cat"),
            arguments: [],
            stdin: Data("one\ntwo\n".utf8),
            timeout: 5
        )
        #expect(runner.invocations.last?.stdinLines == ["one", "two"])
    }

    @Test func converseStopsAtTheFirstCompletingLine() async throws {
        let runner = FakeProcessRunner()
        runner.onConverse(tool: "codex") { _, _ in ["ready", "partial", "done", "never"] }
        let executable = URL(fileURLWithPath: "/opt/homebrew/bin/codex")
        let lines = try await runner.converse(
            executable: executable,
            arguments: ["app-server"],
            stdinLines: ["{\"id\":1}"],
            timeout: 5,
            isComplete: { $0 == "done" }
        )
        #expect(lines == ["ready", "partial", "done"])
        #expect(runner.invocations.last == FakeProcessRunner.Invocation(
            executable: executable,
            arguments: ["app-server"],
            stdinLines: ["{\"id\":1}"]
        ))
    }

    @Test func converseWithoutACompletingLineReturnsEveryLine() async throws {
        let runner = FakeProcessRunner()
        runner.onConverse(tool: "codex") { _, _ in ["a", "b"] }
        let lines = try await runner.converse(
            executable: URL(fileURLWithPath: "/opt/homebrew/bin/codex"),
            arguments: [],
            stdinLines: [],
            timeout: 5,
            isComplete: { _ in false }
        )
        #expect(lines == ["a", "b"])
    }

    @Test func converseHandlerReceivesTheStdinLines() async throws {
        let runner = FakeProcessRunner()
        runner.onConverse(tool: "codex") { _, stdinLines in ["received \(stdinLines.count)"] }
        let lines = try await runner.converse(
            executable: URL(fileURLWithPath: "/opt/homebrew/bin/codex"),
            arguments: [],
            stdinLines: ["one", "two", "three"],
            timeout: 5,
            isComplete: { _ in true }
        )
        #expect(lines == ["received 3"])
    }

    @Test func converseWithoutAHandlerFailsWithNotInstalled() async {
        let runner = FakeProcessRunner()
        do {
            _ = try await runner.converse(
                executable: URL(fileURLWithPath: "/opt/homebrew/bin/codex"),
                arguments: [],
                stdinLines: [],
                timeout: 5,
                isComplete: { _ in true }
            )
            Issue.record("a converse without a handler succeeded")
        } catch let error as ProviderError {
            guard case .notInstalled = error else {
                Issue.record("expected notInstalled, got \(error)")
                return
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(runner.invocations.count == 1)
    }
}
