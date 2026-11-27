import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The checks themselves: the order of the calls, the default account each provider is asked about, and the outcomes.
@Suite struct ProbeRunnerTests {
    private let now = ProbeTestSupport.now

    @Test func providersAreCheckedOneAfterAnotherWithDetectBeforeFetch() async {
        let log = ProbeCallLog()
        let registry = ProviderRegistry([
            ProbeScriptedProvider(kind: .codex, detection: .found("Signed in."),
                                  script: .reading(ProbeTestSupport.codexReading()), log: log),
            ProbeScriptedProvider(kind: .grokBot, detection: .notFound("Not installed."),
                                  script: .failure(.notInstalled("Grok Bot has not stored any data on this Mac.")), log: log),
        ])
        let parts = TestEnvironment.make()

        _ = await ProbeRunner.run(kinds: [.codex, .grokBot], registry: registry, environment: parts.environment)

        #expect(log.recordedCalls == ["detect codex", "fetch codex", "detect grokBot", "fetch grokBot"])
    }

    @Test func eachCheckAsksAboutADefaultAccountOfItsKindCreatedAtTheCurrentTime() async {
        let log = ProbeCallLog()
        let registry = ProviderRegistry([
            ProbeScriptedProvider(kind: .codex, detection: .found("Signed in."),
                                  script: .reading(ProbeTestSupport.codexReading()), log: log),
            ProbeScriptedProvider(kind: .manual, detection: .notFound("Custom agents are added by hand."),
                                  script: .failure(.unavailable("Add at least one window to this agent.")), log: log),
        ])
        let parts = TestEnvironment.make()

        _ = await ProbeRunner.run(kinds: [.codex, .manual], registry: registry, environment: parts.environment)

        let accounts = log.fetchedAccounts
        #expect(accounts.count == 2)
        #expect(accounts[0].name == "Codex")
        #expect(accounts[0].provider == .codex)
        #expect(accounts[0].settings.isEmpty)
        #expect(accounts[0].manualWindows.isEmpty)
        #expect(accounts[0].createdAt == now)
        #expect(accounts[1].name == "Custom Agent")
        #expect(accounts[1].provider == .manual)
        #expect(accounts[1].manualWindows.map(\.title) == ["5-hour window", "Weekly"])
    }

    @Test func aReadingIsReportedUnchangedWithTheCatalogName() async {
        let log = ProbeCallLog()
        let reading = ProbeTestSupport.codexReading()
        let registry = ProviderRegistry([
            ProbeScriptedProvider(kind: .codex, detection: .found("Signed in."), script: .reading(reading), log: log),
        ])
        let parts = TestEnvironment.make()

        let entries = await ProbeRunner.run(kinds: [.codex], registry: registry, environment: parts.environment)

        #expect(entries.count == 1)
        #expect(entries[0].kind == .codex)
        #expect(entries[0].name == "Codex")
        #expect(entries[0].detection == .found("Signed in."))
        #expect(entries[0].outcome == .success(reading))
    }

    @Test func aProviderErrorIsReportedAsTheOutcome() async {
        let log = ProbeCallLog()
        let error = ProviderError.needsAuthentication("Codex is signed out. Run `codex login`.")
        let registry = ProviderRegistry([
            ProbeScriptedProvider(kind: .codex, detection: .found("Signed in."), script: .failure(error), log: log),
        ])
        let parts = TestEnvironment.make()

        let entries = await ProbeRunner.run(kinds: [.codex], registry: registry, environment: parts.environment)

        #expect(entries[0].outcome == .failure(error))
    }

    @Test func anErrorThatIsNotAProviderErrorIsReportedAsAnUnexpectedError() async {
        let log = ProbeCallLog()
        let registry = ProviderRegistry([
            ProbeScriptedProvider(kind: .codex, detection: .found("Signed in."), script: .foreignError, log: log),
        ])
        let parts = TestEnvironment.make()

        let entries = await ProbeRunner.run(kinds: [.codex], registry: registry, environment: parts.environment)

        #expect(entries[0].outcome == .failure(.invalidResponse("Unexpected error.")))
    }

    @Test func aKindWithoutARegisteredProviderIsReportedAsUnavailableAndNotSkipped() async {
        let parts = TestEnvironment.make()
        let registry = ProviderRegistry([ManualProvider()])

        let entries = await ProbeRunner.run(kinds: [.codex], registry: registry, environment: parts.environment)

        #expect(entries.count == 1)
        #expect(entries[0].kind == .codex)
        #expect(entries[0].detection == .notFound("Cupo has no reader for this type of agent."))
        #expect(entries[0].outcome == .failure(.unavailable("Cupo has no reader for this type of agent.")))
    }

    @Test func theManualProviderReadsTheStandardWindowsOfADefaultAccount() async {
        let parts = TestEnvironment.make()
        let registry = ProviderRegistry([ManualProvider()])

        let entries = await ProbeRunner.run(kinds: [.manual], registry: registry, environment: parts.environment)
        let reading = try? entries[0].outcome.get()

        #expect(reading?.windows.map(\.title) == ["5-hour window", "Weekly"])
        // The schedules are placeholders until the user sets a reset, so no window has a reset time (E4.7, P11.5). Each keeps the
        // length of its standard period.
        #expect(reading?.windows.allSatisfy { $0.resetsAt == nil } == true)
        #expect(reading?.windows.first?.duration == 18_000)
        #expect(reading?.windows.last?.duration == 604_800)
        #expect(reading?.windows.allSatisfy { $0.usedFraction == 0 } == true)
    }
}
