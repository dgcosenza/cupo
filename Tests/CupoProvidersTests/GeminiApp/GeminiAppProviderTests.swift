import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The Gemini app provider over the fakes: detection in both application folders, and the hand-entered windows it reports.
///
/// Nothing is read from the app or from the network, so every expectation is computed from the windows the test enters.
@Suite struct GeminiAppProviderTests {
    private let provider = GeminiAppProvider()
    private let now = TestEnvironment.referenceNow

    /// A five-hour window whose current period began 1 000 s ago, with 37.5% used entered 500 s ago.
    private func enteredWindow() -> ManualWindow {
        ManualWindow(title: "Chat", kind: .fiveHour, periodSeconds: 18_000, anchor: now.addingTimeInterval(-1_000),
                     usedPercent: 37.5, usedUpdatedAt: now.addingTimeInterval(-500))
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

    @Test func kindIsGeminiApp() {
        #expect(provider.kind == .geminiApp)
    }

    @Test func theAppInApplicationsIsFound() async {
        let parts = TestEnvironment.make()
        parts.files.setFile(URL(fileURLWithPath: "/Applications/Gemini.app/Contents/Info.plist"), "")
        let detection = await provider.detect(in: parts.environment)
        #expect(detection == .found("The Gemini app is installed on this Mac."))
        #expect(detection.isDetected)
    }

    @Test func theAppInTheUserApplicationsFolderIsFound() async {
        let parts = TestEnvironment.make()
        parts.files.setFile(URL(fileURLWithPath: "/Users/tester/Applications/Gemini.app/Contents/Info.plist"), "")
        let detection = await provider.detect(in: parts.environment)
        #expect(detection == .found("The Gemini app is installed on this Mac."))
    }

    @Test func withoutTheAppDetectionReportsItNotFound() async {
        let parts = TestEnvironment.make()
        parts.files.setFile(URL(fileURLWithPath: "/Applications/Gemini Helper.app/Contents/Info.plist"), "")
        let detection = await provider.detect(in: parts.environment)
        #expect(detection == .notFound("The Gemini app was not found on this Mac."))
        #expect(!detection.isDetected)
    }

    @Test func detectionMakesNoRequestAndLaunchesNothing() async {
        let parts = TestEnvironment.make()
        _ = await provider.detect(in: parts.environment)
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
        #expect(parts.keychain.lookupCount == 0)
    }

    // MARK: Fetch flow

    @Test func accountWithoutWindowsIsUnavailable() async throws {
        let parts = TestEnvironment.make()
        let account = AgentAccount(name: "Gemini", provider: .geminiApp)
        let error = await thrownError { try await provider.fetchUsage(for: account, in: parts.environment) }
        let providerError = try #require(error as? ProviderError)
        #expect(providerError == .unavailable("Add at least one window to this agent."))
    }

    @Test func enteredWindowsAreReportedAsAManualReadingWithTheirEntryTime() async throws {
        let parts = TestEnvironment.make()
        let entered = enteredWindow()
        let account = AgentAccount(name: "Gemini", provider: .geminiApp, manualWindows: [entered])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        let expected = QuotaWindow(
            id: "manual:\(entered.id.uuidString)",
            kind: .fiveHour,
            title: "Chat",
            usedFraction: 0.375,
            resetsAt: now.addingTimeInterval(17_000),
            duration: 18_000
        )
        #expect(reading == ProviderReading(windows: [expected], source: .manual, dataAsOf: now.addingTimeInterval(-500)))
        #expect(reading.planName == nil)
        #expect(reading.accountLabel == nil)
        #expect(reading.facts.isEmpty)
    }

    @Test func aWindowWhoseUsageWasNeverEnteredSaysSoAndShowsNoUsage() async throws {
        let parts = TestEnvironment.make()
        let window = ManualWindow(title: "Chat", kind: .fiveHour, periodSeconds: 18_000,
                                  anchor: now.addingTimeInterval(-1_000), usedPercent: 60,
                                  usedUpdatedAt: ManualWindow.neverEntered)
        let account = AgentAccount(name: "Gemini", provider: .geminiApp, manualWindows: [window])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        let result = try #require(reading.windows.first)
        #expect(result.reading == .missing)
        #expect(result.note == "Not entered yet")
        #expect(result.usedFraction == 0)
        #expect(result.resetsAt == now.addingTimeInterval(17_000))
        #expect(reading.dataAsOf == nil)
    }

    @Test func usageFromAnEarlierPeriodDoesNotCountInTheCurrentOne() async throws {
        let parts = TestEnvironment.make()
        let stale = ManualWindow(title: "Chat", kind: .fiveHour, periodSeconds: 18_000,
                                 anchor: now.addingTimeInterval(-1_000), usedPercent: 90,
                                 usedUpdatedAt: now.addingTimeInterval(-20_000))
        let account = AgentAccount(name: "Gemini", provider: .geminiApp, manualWindows: [stale])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        #expect(reading.windows.first?.usedFraction == 0)
        #expect(reading.windows.first?.reading == .outdated)
        #expect(reading.windows.first?.note == "Not updated since the last reset")
        #expect(reading.dataAsOf == now.addingTimeInterval(-20_000))
    }

    @Test func anAnchorInTheFutureIsTheFirstReset() async throws {
        let parts = TestEnvironment.make()
        let future = ManualWindow(title: "Chat", kind: .fiveHour, periodSeconds: 18_000,
                                  anchor: now.addingTimeInterval(3_600), usedPercent: 0, usedUpdatedAt: now)
        let account = AgentAccount(name: "Gemini", provider: .geminiApp, manualWindows: [future])

        let reading = try await provider.fetchUsage(for: account, in: parts.environment)

        #expect(reading.windows.first?.resetsAt == now.addingTimeInterval(3_600))
    }

    @Test func theReadingFollowsTheClock() async throws {
        let parts = TestEnvironment.make()
        let window = ManualWindow(title: "Chat", kind: .fiveHour, periodSeconds: 18_000,
                                  anchor: now.addingTimeInterval(3_600), usedPercent: 0, usedUpdatedAt: now)
        let account = AgentAccount(name: "Gemini", provider: .geminiApp, manualWindows: [window])

        let before = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(before.windows.first?.resetsAt == now.addingTimeInterval(3_600))

        parts.clock.advance(by: 3_600)
        let after = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(after.windows.first?.resetsAt == now.addingTimeInterval(3_600 + 18_000))
    }

    // MARK: No I/O, no settings

    @Test func fetchMakesNoRequestAndLaunchesNothing() async throws {
        let parts = TestEnvironment.make()
        let account = AgentAccount(name: "Gemini", provider: .geminiApp, manualWindows: [enteredWindow()])
        _ = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
        #expect(parts.keychain.lookupCount == 0)
    }

    @Test func storedSettingsDoNotChangeTheReading() async throws {
        // The Gemini app has no data-source settings, so an override stored on the account is ignored.
        let parts = TestEnvironment.make()
        let entered = enteredWindow()
        let plain = AgentAccount(id: UUID(), name: "Gemini", provider: .geminiApp, manualWindows: [entered])
        let configured = AgentAccount(
            id: plain.id,
            name: "Gemini",
            provider: .geminiApp,
            settings: ["homePath": "~/.gemini", "cliPath": "/usr/local/bin/gemini"],
            manualWindows: [entered]
        )

        let withoutSettings = try await provider.fetchUsage(for: plain, in: parts.environment)
        let withSettings = try await provider.fetchUsage(for: configured, in: parts.environment)

        #expect(withSettings == withoutSettings)
    }
}
