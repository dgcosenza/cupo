import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The OpenRouter part of the reading through the fakes: the key that is used, the request that is sent, the windows and facts
/// that an answer adds, and the failures that only add a fact.
@Suite struct OpenCodeKeyFlowTests {
    /// A rig whose database exists and holds the fixture usage row.
    private func makeRig() -> OpenCodeRig {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.answerQueries(OpenCodeFixtures.usageRow)
        return rig
    }

    /// The usage facts of the fixture row, which every reading has: the three periods and the models of the week.
    private let usageFacts = [
        UsageFact(label: "Last 5 hours", value: "1.25M tokens · $0.42"),
        UsageFact(label: "Today", value: "4.3M tokens · $1.37"),
        UsageFact(label: "This week", value: "286M tokens · $8.72"),
        UsageFact(label: "Models this week", value: "nemotron-3-ultra-free, openrouter/nvidia/nemotron-3-super-120b-a12b:free"),
    ]

    // MARK: What an answer adds

    @Test func theFreeTierKeyAddsTheFreeRequestWindowAndThePlanFact() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)

        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.windows.map(\.id) == ["openrouter_free_daily"])
        let window = try #require(reading.windows.first)
        #expect(window.title == "OpenRouter free requests")
        #expect(window.kind == .daily)
        #expect(window.usedFraction == 0.24)
        #expect(window.duration == 86_400)
        #expect(window.note == "38 of 50 requests left today")
        // The free requests reset at the next midnight in UTC: 2026-10-12 00:00 UTC after the reference clock.
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_791_763_200))
        #expect(window.tokensUsed == nil)
        #expect(window.estimatedTokensLeft == nil)
        #expect(reading.facts == usageFacts + [UsageFact(label: "OpenRouter plan", value: "Free tier")])
    }

    @Test func theBudgetKeyAddsTheFreeRequestWindowThenTheBudgetWindowAndThePaidFact() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.budgetKey)

        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.windows.map(\.id) == ["openrouter_free_daily", "openrouter_budget"])
        let budget = try #require(reading.windows.last)
        #expect(budget.title == "OpenRouter budget")
        #expect(budget.kind == .weekly)
        #expect(budget.usedFraction == 0.3125)
        #expect(budget.duration == 604_800)
        #expect(budget.note == "$13.75 of $20.00 left")
        // 2026-10-19 00:00 UTC, as the key answer states it.
        #expect(budget.resetsAt == Date(timeIntervalSince1970: 1_792_368_000))
        #expect(reading.facts == usageFacts + [UsageFact(label: "OpenRouter plan", value: "Paid")])
    }

    @Test func aDayWithoutOpenRouterMessagesAddsNoOpenRouterWindowEvenWithASavedKey() async throws {
        let answers: [(key: String, plan: String)] = [
            (OpenCodeFixtures.freeTierKey, "Free tier"),
            (OpenCodeFixtures.budgetKey, "Paid"),
        ]
        // The fixture still lists an OpenRouter model among the models of the week: only today's messages decide the windows.
        let row = OpenCodeFixtures.usageRow.replacingOccurrences(of: "\"openrouter_today\":1", with: "\"openrouter_today\":0")
        for answer in answers {
            let rig = OpenCodeRig()
            rig.addDatabase()
            rig.answerQueries(row)
            rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
            rig.answerKey(status: 200, json: answer.key)
            let reading = try await rig.reading(for: OpenCodeRig.account())
            #expect(reading.windows.isEmpty)
            // The plan fact still describes the saved key.
            #expect(reading.facts.last == UsageFact(label: "OpenRouter plan", value: answer.plan))
        }
    }

    @Test func aRejectedKeyAddsTheRejectionFactAndNoWindow() async throws {
        for status in [401, 403] {
            let rig = makeRig()
            rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
            rig.answerKey(status: status, json: "{\"error\":{\"code\":\(status)}}")
            let reading = try await rig.reading(for: OpenCodeRig.account())
            #expect(reading.windows.isEmpty, "HTTP \(status)")
            #expect(reading.facts == usageFacts + [UsageFact(label: "OpenRouter", value: "The saved key was rejected.")], "HTTP \(status)")
        }
    }

    @Test func anAnswerThatIsNotAllowanceAddsTheUnreachableFactAndNoWindow() async throws {
        let answers: [(status: Int, json: String)] = [
            (500, "{\"error\":\"server\"}"),
            (429, "{\"error\":\"slow down\"}"),
            (404, "{}"),
            (200, "not json at all"),
            (200, "{\"unexpected\":true}"),
        ]
        for answer in answers {
            let rig = makeRig()
            rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
            rig.answerKey(status: answer.status, json: answer.json)
            let reading = try await rig.reading(for: OpenCodeRig.account())
            #expect(reading.windows.isEmpty, "HTTP \(answer.status)")
            #expect(reading.facts == usageFacts + [UsageFact(label: "OpenRouter", value: "Not reachable right now.")], "HTTP \(answer.status)")
        }
    }

    // MARK: The credit

    @Test func aFreeTierKeyWithNoCreditLoadedAddsTheCreditFact() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        rig.answerCredits(status: 200, json: OpenCodeFixtures.creditsFree)

        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts == usageFacts + [
            UsageFact(label: "OpenRouter plan", value: "Free tier"),
            UsageFact(label: "OpenRouter credit", value: "$0.00 left"),
        ])
    }

    @Test func aPaidKeyWithCreditLoadedAddsItsShareOfTheCredit() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.budgetKey)
        rig.answerCredits(status: 200, json: OpenCodeFixtures.creditsPaid)

        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts == usageFacts + [
            UsageFact(label: "OpenRouter plan", value: "Paid"),
            UsageFact(label: "OpenRouter credit", value: "$17.50 of $25.00 left"),
        ])
    }

    @Test func aFailedCreditsRequestOnlyLeavesTheCreditOut() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        rig.answerCredits(status: 500, json: "{\"error\":\"server\"}")

        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts == usageFacts + [UsageFact(label: "OpenRouter plan", value: "Free tier")])
    }

    @Test func aRejectedKeyAsksNothingAboutCredit() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 401, json: "{}")
        _ = try await rig.reading(for: OpenCodeRig.account())
        #expect(rig.parts.http.requests.count == 1)
    }

    @Test func aCancelledCreditsRequestPropagatesCancellation() async {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        rig.parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits") { _ in
            throw CancellationError()
        }
        let thrown = await rig.thrownError(for: OpenCodeRig.account())
        #expect(thrown is CancellationError)
    }

    @Test func aFailedRequestNeverFailsTheUsageReading() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        // No route answers the request, so the fake fails it as a transport error.
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts == usageFacts + [UsageFact(label: "OpenRouter", value: "Not reachable right now.")])
    }

    @Test func aNonProviderErrorFromTheTransportAlsoOnlyAddsTheFact() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key") { _ in
            throw OpenCodeTransportFailure()
        }
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts.last == UsageFact(label: "OpenRouter", value: "Not reachable right now."))
    }

    @Test func aCancelledKeyRequestPropagatesCancellation() async {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key") { _ in
            throw CancellationError()
        }
        let thrown = await rig.thrownError(for: OpenCodeRig.account())
        #expect(thrown is CancellationError)
    }

    // MARK: The request

    @Test func theKeyRequestIsAGetWithTheBearerKeyAndTheCommonHeaders() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        _ = try await rig.reading(for: OpenCodeRig.account())

        let requests = rig.parts.http.requests
        #expect(requests.count == 2)
        let request = try #require(requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://openrouter.ai/api/v1/key")
        #expect(request.headers == [
            "Authorization": "Bearer FAKE-OPENROUTER-KEY",
            "Accept": "application/json",
            "User-Agent": ProviderEnvironment.defaultUserAgent,
        ])
        #expect(request.body == nil)
        // The credit is asked with the same key right after the key was accepted.
        #expect(requests.last?.url == OpenRouterKeyCheck.creditsURL)
        #expect(requests.last?.headers["Authorization"] == "Bearer FAKE-OPENROUTER-KEY")
    }

    @Test func theOnlyHostThatIsContactedIsOpenRouter() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        _ = try await rig.reading(for: OpenCodeRig.account())
        #expect(rig.parts.http.requests.allSatisfy { $0.url.host == "openrouter.ai" })
    }

    // MARK: Which key is used

    @Test func theDefaultKeysFileSuppliesTheKey() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        _ = try await rig.reading(for: OpenCodeRig.account())
        #expect(rig.parts.http.requests.first?.headers["Authorization"] == "Bearer FAKE-OPENROUTER-KEY")
    }

    @Test func theKeysFileSettingIsReadBeforeTheDefaultKeysFile() async throws {
        let rig = makeRig()
        rig.write("OPENROUTER_API_KEY=FAKE-CUSTOM-KEY\n", at: URL(fileURLWithPath: "/Users/tester/keys/custom.env"))
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.keysFilePath: "~/keys/custom.env"])
        _ = try await rig.reading(for: account)
        #expect(rig.parts.http.requests.first?.headers["Authorization"] == "Bearer FAKE-CUSTOM-KEY")
    }

    @Test func theAuthFileSuppliesTheKeyWhenNoKeysFileExists() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.authJSON, at: OpenCodeRig.authFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        _ = try await rig.reading(for: OpenCodeRig.account())
        #expect(rig.parts.http.requests.first?.headers["Authorization"] == "Bearer FAKE-OPENROUTER-KEY-FROM-AUTH")
    }

    @Test func noKeyInAnyLocationMakesNoRequestAndAddsNoFact() async throws {
        let rig = makeRig()
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(rig.parts.http.requests.isEmpty)
        #expect(reading.facts == usageFacts)
    }

    @Test func aKeysFileWithoutTheKeyLetsTheAuthFileSupplyTheRequest() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv.replacingOccurrences(of: "OPENROUTER_API_KEY", with: "OTHER_KEY"), at: OpenCodeRig.keysFile)
        rig.write(OpenCodeFixtures.authJSON, at: OpenCodeRig.authFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        _ = try await rig.reading(for: OpenCodeRig.account())
        #expect(rig.parts.http.requests.first?.headers["Authorization"] == "Bearer FAKE-OPENROUTER-KEY-FROM-AUTH")
    }

    // MARK: Exact remainders (P10.3)

    @Test func onlyTheTokenBudgetWindowsReportAnExactRemainder() async throws {
        let rig = makeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: 200, json: OpenCodeFixtures.budgetKey)
        let account = OpenCodeRig.account(settings: [
            ProviderSettingKey.dailyTokenBudget: "5M",
            ProviderSettingKey.weeklyTokenBudget: "100M",
        ])
        let reading = try await rig.reading(for: account)
        #expect(reading.windows.map(\.id) == ["openrouter_free_daily", "openrouter_budget", "budget_daily", "budget_weekly"])
        #expect(reading.windows.map(\.tokensLeftIsExact) == [false, false, true, true])
    }
}

