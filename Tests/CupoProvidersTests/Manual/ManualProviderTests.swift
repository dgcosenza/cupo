import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The custom-agent provider over the fakes: detection, the fetch flow, the clock, settings and the absence of I/O.
///
/// The provider has no fixtures and no request, so every expectation is computed from the windows the test enters.
@Suite struct ManualProviderTests {
    private let provider = ManualProvider()
    private let now = TestEnvironment.referenceNow

    /// Strings that stand in for secrets. No message or reading may contain them.
    private let fakeSecrets = ["FAKE-SECRET-NOTE", "FAKE-SECRET-PATH"]

    /// A five-hour window whose current period began 1 000 s ago, with 37.5% used entered 500 s ago.
    private func enteredWindow(id: UUID = UUID()) -> ManualWindow {
        ManualWindow(id: id, title: "Team quota", kind: .fiveHour, periodSeconds: 18_000,
                     anchor: now.addingTimeInterval(-1_000), usedPercent: 37.5,
                     usedUpdatedAt: now.addingTimeInterval(-500))
    }

    /// Runs `operation` and returns the error it throws, or `nil` when it returns normally.
    private func thrownError<T>(_ operation: () async throws -> T) async -> (any Error)? {
        do {
            _ = try await operation()
            return nil
        } catch {
            return error
        }
    }

    // MARK: Identity and detection

    @Test func kindIsManual() {
        #expect(provider.kind == .manual)
    }

    @Test func detectIsAlwaysNotFoundWithTheHandMadeSentence() async {
        let parts = TestEnvironment.make()
        let detection = await provider.detect(in: parts.environment)
        #expect(detection == .notFound("Custom agents are added by hand."))
        #expect(detection.isDetected == false)
    }

    @Test func detectMakesNoRequestAndLaunchesNothing() async {
        let parts = TestEnvironment.make()
        _ = await provider.detect(in: parts.environment)
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
        #expect(parts.keychain.lookupCount == 0)
    }

    // MARK: Fetch flow

    @Test func accountWithoutWindowsIsUnavailable() async throws {
        let parts = TestEnvironment.make()
        let account = AgentAccount(name: "Empty", provider: .manual)
        let error = await thrownError { try await provider.fetchUsage(for: account, in: parts.environment) }
        let providerError = try #require(error as? ProviderError)
        #expect(providerError == .unavailable("Add at least one window to this agent."))
    }

    @Test func accountWithWindowsReturnsAWholeManualReading() async throws {
        let parts = TestEnvironment.make()
        let entered = enteredWindow()
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [entered])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        let expected = QuotaWindow(
            id: "manual:\(entered.id.uuidString)",
            kind: .fiveHour,
            title: "Team quota",
            usedFraction: 0.375,
            resetsAt: now.addingTimeInterval(17_000),
            duration: 18_000
        )
        #expect(reading == ProviderReading(windows: [expected], source: .manual, dataAsOf: now.addingTimeInterval(-500)))
        #expect(reading.planName == nil)
        #expect(reading.accountLabel == nil)
        #expect(reading.facts.isEmpty)
        #expect(reading.dataAsOf == now.addingTimeInterval(-500))
        #expect(reading.source == .manual)
    }

    @Test func windowsKeepTheOrderInWhichTheyWereEntered() async throws {
        let parts = TestEnvironment.make()
        let first = enteredWindow()
        var second = enteredWindow()
        second.title = "Second"
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [first, second])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        #expect(reading.windows.map(\.title) == ["Team quota", "Second"])
        #expect(reading.windows.map(\.id) == ["manual:\(first.id.uuidString)", "manual:\(second.id.uuidString)"])
    }

    @Test func fetchReadsTheWindowsAtTheEnvironmentsCurrentTime() async throws {
        let parts = TestEnvironment.make()
        let entered = ManualWindow(title: "Session", kind: .fiveHour, periodSeconds: 18_000,
                                   anchor: now.addingTimeInterval(3_600), usedPercent: 0, usedUpdatedAt: now)
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [entered])

        let before = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(before.windows.first?.resetsAt == now.addingTimeInterval(3_600))

        parts.clock.advance(by: 3_600)
        let after = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(after.windows.first?.resetsAt == now.addingTimeInterval(3_600 + 18_000))
    }

    @Test func aWindowWithANonFiniteAnchorReportsAnUnknownResetWhileOthersKeepTheirs() async throws {
        // The broken window degrades to an unknown reset; the reading still succeeds and the next window is unaffected.
        let parts = TestEnvironment.make()
        let broken = ManualWindow(title: "Broken", kind: .fiveHour, periodSeconds: 18_000,
                                  anchor: Date(timeIntervalSinceReferenceDate: .nan), usedPercent: 40, usedUpdatedAt: now)
        let working = enteredWindow()
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [broken, working])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        #expect(reading.windows.map(\.title) == ["Broken", "Team quota"])
        #expect(reading.windows[0].resetsAt == nil)
        #expect(reading.windows[0].usedFraction == 0)
        #expect(reading.windows[1].resetsAt == now.addingTimeInterval(17_000))
        #expect(reading.windows[1].usedFraction == 0.375)
    }

    // MARK: No I/O, no settings

    @Test func fetchMakesNoRequestAndLaunchesNothing() async throws {
        let parts = TestEnvironment.make()
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [enteredWindow()])
        _ = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
        #expect(parts.keychain.lookupCount == 0)
    }

    @Test func settingsOverridesDoNotChangeTheReading() async throws {
        // A manual agent has no data-source settings, so any stored override is ignored.
        let parts = TestEnvironment.make()
        let entered = enteredWindow()
        let plain = AgentAccount(id: UUID(), name: "Custom", provider: .manual, manualWindows: [entered])
        let configured = AgentAccount(
            id: plain.id,
            name: "Custom",
            provider: .manual,
            settings: ["cliPath": "/usr/local/bin/agy", "homePath": "~/.codex"],
            manualWindows: [entered]
        )

        let withoutSettings = try await provider.fetchUsage(for: plain, in: parts.environment)
        let withSettings = try await provider.fetchUsage(for: configured, in: parts.environment)

        #expect(withSettings == withoutSettings)
        #expect(parts.processes.invocations.isEmpty)
        #expect(parts.http.requests.isEmpty)
    }

    @Test func noErrorOrDetectionMessageContainsSecretMaterial() async throws {
        // The account carries fake secrets in fields the provider must never echo.
        let parts = TestEnvironment.make()
        let account = AgentAccount(name: "Custom", provider: .manual, notes: fakeSecrets[0],
                                   settings: ["cliPath": fakeSecrets[1]])
        let error = await thrownError { try await provider.fetchUsage(for: account, in: parts.environment) }
        let providerError = try #require(error as? ProviderError)
        let detection = await provider.detect(in: parts.environment)

        for secret in fakeSecrets {
            #expect(!providerError.message.contains(secret))
            #expect(!detection.summary.contains(secret))
        }
    }

    // MARK: Notes and the data date

    @Test func aWindowNeverEnteredReportsItsNoteAndNoUsageAndNoDataDate() async throws {
        let parts = TestEnvironment.make()
        let neverEntered = ManualWindow(title: "Team quota", kind: .fiveHour, periodSeconds: 18_000,
                                        anchor: now.addingTimeInterval(-1_000), usedPercent: 50,
                                        usedUpdatedAt: ManualWindow.neverEntered)
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [neverEntered])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        #expect(reading.windows.first?.note == "Not entered yet")
        #expect(reading.windows.first?.usedFraction == 0)
        #expect(reading.windows.first?.resetsAt == now.addingTimeInterval(17_000))
        #expect(reading.dataAsOf == nil)
    }

    @Test func theDataDateIsTheLatestEnteredUsageAcrossTheWindows() async throws {
        let parts = TestEnvironment.make()
        let earlier = ManualWindow(title: "Earlier", kind: .fiveHour, periodSeconds: 18_000,
                                   anchor: now.addingTimeInterval(-1_000), usedPercent: 10,
                                   usedUpdatedAt: now.addingTimeInterval(-900))
        let later = ManualWindow(title: "Later", kind: .weekly, periodSeconds: 604_800,
                                 anchor: now.addingTimeInterval(-1_000), usedPercent: 20,
                                 usedUpdatedAt: now.addingTimeInterval(-60))
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [earlier, later])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        #expect(reading.dataAsOf == now.addingTimeInterval(-60))
    }

    @Test func anEarlierEntryIsReportedAsAnOutdatedReadingWithoutAPercentage() async throws {
        let parts = TestEnvironment.make()
        let stale = ManualWindow(title: "Team quota", kind: .fiveHour, periodSeconds: 18_000,
                                 anchor: now.addingTimeInterval(-1_000), usedPercent: 90,
                                 usedUpdatedAt: now.addingTimeInterval(-20_000))
        let account = AgentAccount(name: "Custom", provider: .manual, manualWindows: [stale])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        let window = try #require(reading.windows.first)
        #expect(window.reading == .outdated)
        #expect(window.usedFraction == 0)
        #expect(window.note == "Not updated since the last reset")
        #expect(window.resetsAt == now.addingTimeInterval(17_000))
        #expect(reading.dataAsOf == now.addingTimeInterval(-20_000))
    }
}
