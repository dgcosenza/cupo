import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The reading of each sanitized answer in docs/fixtures/gitHubCopilot, as the fetch flow returns it.
@Suite struct GitHubCopilotFixtureReadingTests {
    private let account = AgentAccount(name: "GitHub Copilot", provider: .gitHubCopilot)
    /// 2026-11-01T00:00:00Z: the renewal of every fixture.
    private let november = Date(timeIntervalSince1970: 1_793_491_200)
    /// The length of October, the month that ends at the renewal.
    private let october: TimeInterval = 31 * 86_400

    /// The reading that the fetch flow returns when the usage endpoint answers `body` with HTTP 200.
    private func read(_ body: String) async throws -> ProviderReading {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.answerUsage(body: body)
        return try await GitHubCopilotProvider().fetchUsage(for: account, in: rig.environment)
    }

    @Test func theFreeSignInReadsItsTwoLimitedAllowances() async throws {
        let reading = try await read(GitHubCopilotFixtures.userFree)
        #expect(reading.windows.map(\.id) == ["chat", "completions"])
        #expect(reading.planName == "Individual Free")
        #expect(reading.accountLabel == "octo-example")
        #expect(reading.facts.isEmpty)
        #expect(reading.source == .liveAPI)
    }

    @Test func theChatWindowShowsTheShareUsedAndTheLeftNote() async throws {
        let reading = try await read(GitHubCopilotFixtures.userFree)
        let chat = try #require(reading.windows.first { $0.id == "chat" })
        #expect(chat.title == "Chat messages")
        #expect(chat.kind == .monthly)
        #expect(chat.reading == .current)
        #expect(chat.usedFraction == 0.375)
        #expect(chat.note == "125 of 200 left")
        #expect(chat.resetsAt == november)
        #expect(chat.duration == october)
    }

    @Test func theCompletionsWindowWithEverythingLeftShowsNothingUsed() async throws {
        let reading = try await read(GitHubCopilotFixtures.userFree)
        let completions = try #require(reading.windows.first { $0.id == "completions" })
        #expect(completions.title == "Completions")
        #expect(completions.reading == .current)
        #expect(completions.usedFraction == 0)
        #expect(completions.note == "2000 of 2000 left")
        #expect(completions.resetsAt == november)
        #expect(completions.duration == october)
    }

    @Test func aPaidPlanReadsItsLimitedPremiumRequestsOnly() async throws {
        let reading = try await read(GitHubCopilotFixtures.userPremium)
        #expect(reading.windows.map(\.id) == ["premium_interactions"])
        #expect(reading.planName == "Individual")
        #expect(reading.facts.isEmpty)
    }

    @Test func thePremiumWindowShowsTheShareUsedAndItsAllowance() async throws {
        let reading = try await read(GitHubCopilotFixtures.userPremium)
        let premium = try #require(reading.windows.first)
        #expect(premium.title == "Premium requests")
        // 70% left is 30% used; the remainder is computed in binary, so the comparison allows for rounding.
        #expect(abs(premium.usedFraction - 0.3) < 1e-9)
        #expect(premium.note == "210 of 300 left")
        #expect(premium.resetsAt == november)
        #expect(premium.duration == october)
    }

    @Test func aPlanWhoseAllowancesAreAllUnlimitedHasNoWindowsAndSaysSo() async throws {
        let reading = try await read(GitHubCopilotFixtures.userUnlimited)
        #expect(reading.windows.isEmpty)
        #expect(reading.planName == "Business")
        #expect(reading.facts == [UsageFact(label: "Allowances", value: "Unlimited on this plan")])
    }
}
