import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The registries that the app and the probe are built from: every kind has a live provider, and the token logs
/// are read for the two agents that keep them. Building a registry performs no I/O.
@Suite struct LiveProvidersTests {
    @Test func everyKindHasALiveProvider() {
        #expect(LiveProviders.registry().kinds == ProviderKind.allCases)
    }

    @Test func theTokenLogsAreReadForClaudeCodeAndCodexOnly() {
        #expect(LiveProviders.tokenLogs().kinds == [.claudeCode, .codex])
    }

    @Test func theLiveTokenLogReadersAreTheOnesOfTheirAgents() {
        let logs = LiveProviders.tokenLogs()
        #expect(logs.reader(for: .claudeCode)?.kind == .claudeCode)
        #expect(logs.reader(for: .codex)?.kind == .codex)
        #expect(logs.reader(for: .geminiApp) == nil)
    }
}
