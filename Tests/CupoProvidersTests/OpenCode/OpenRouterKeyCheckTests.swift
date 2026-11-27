import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The OpenRouter key and credits requests and their answers: the requests' exact shape, the status mapping, and the
/// allowance and credits of each fixture.
@Suite struct OpenRouterKeyCheckTests {
    /// Sends the key check with a fake answer for `status` and `json`, and returns the answer and the request that was sent.
    private func check(status: Int, json: String) async throws -> (answer: OpenRouterAnswer, request: HTTPRequest?) {
        let rig = OpenCodeRig()
        rig.answerKey(status: status, json: json)
        let answer = try await OpenRouterKeyCheck.answer(key: "FAKE-OPENROUTER-KEY", in: rig.environment)
        return (answer, rig.parts.http.requests.first)
    }

    // MARK: The request

    @Test func theKeyEndpointIsTheDocumentedLiteral() {
        #expect(OpenRouterKeyCheck.keyURL.absoluteString == "https://openrouter.ai/api/v1/key")
    }

    @Test func theRequestIsAGetWithTheBearerKeyAndTheCommonHeaders() async throws {
        let result = try await check(status: 200, json: OpenCodeFixtures.freeTierKey)
        let request = try #require(result.request)
        #expect(request.method == "GET")
        #expect(request.url == OpenRouterKeyCheck.keyURL)
        #expect(request.headers == [
            "Authorization": "Bearer FAKE-OPENROUTER-KEY",
            "Accept": "application/json",
            "User-Agent": ProviderEnvironment.defaultUserAgent,
        ])
        #expect(request.body == nil)
    }

    @Test func theKeyIsOnlyInTheAuthorizationHeader() async throws {
        let result = try await check(status: 200, json: OpenCodeFixtures.freeTierKey)
        let request = try #require(result.request)
        #expect(!request.url.absoluteString.contains("FAKE-OPENROUTER-KEY"))
        #expect(request.headers.filter { $0.key != "Authorization" }.values.allSatisfy { !$0.contains("FAKE-OPENROUTER-KEY") })
    }

    // MARK: The status mapping

    @Test func aSuccessfulAnswerIsTheAllowance() async throws {
        let result = try await check(status: 200, json: OpenCodeFixtures.freeTierKey)
        guard case .allowance(let allowance, _) = result.answer else {
            Issue.record("The key answer was \(result.answer), not an allowance.")
            return
        }
        #expect(allowance.isFreeTier == true)
    }

    @Test func aRejectedKeyIsRejectedForUnauthorizedAndForbidden() async throws {
        let unauthorized = try await check(status: 401, json: "{}")
        let forbidden = try await check(status: 403, json: "{}")
        #expect(unauthorized.answer == .rejected)
        #expect(forbidden.answer == .rejected)
    }

    @Test func everyOtherStatusIsUnreachable() async throws {
        for status in [302, 400, 404, 429, 500, 503] {
            let result = try await check(status: status, json: OpenCodeFixtures.freeTierKey)
            #expect(result.answer == .unreachable, "HTTP \(status)")
        }
    }

    @Test func aSuccessfulAnswerThatIsNotReadableIsUnreachable() async throws {
        let notJSON = try await check(status: 200, json: "not json")
        let noData = try await check(status: 200, json: "{\"data\":[1,2]}")
        #expect(notJSON.answer == .unreachable)
        #expect(noData.answer == .unreachable)
    }

    @Test func aTransportFailureIsUnreachableAndNeverAThrownError() async throws {
        let rig = OpenCodeRig()
        // No route answers, so the fake fails the request as a transport error.
        let answer = try await OpenRouterKeyCheck.answer(key: "FAKE-OPENROUTER-KEY", in: rig.environment)
        #expect(answer == .unreachable)
    }

    @Test func aCancelledRequestThrowsCancellation() async {
        let rig = OpenCodeRig()
        rig.parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key") { _ in
            throw CancellationError()
        }
        do {
            _ = try await OpenRouterKeyCheck.answer(key: "FAKE-OPENROUTER-KEY", in: rig.environment)
            Issue.record("A cancelled key request returned an answer.")
        } catch is CancellationError {
            // Expected: a cancelled refresh is not recorded as a failed key.
        } catch {
            Issue.record("A cancelled key request threw \(type(of: error)).")
        }
    }

    // MARK: The credit

    @Test func theCreditsEndpointIsTheDocumentedLiteral() {
        #expect(OpenRouterKeyCheck.creditsURL.absoluteString == "https://openrouter.ai/api/v1/credits")
    }

    @Test func theCreditsRequestIsAGetWithTheBearerKeyAndTheCommonHeaders() async throws {
        let rig = OpenCodeRig()
        rig.answerCredits(status: 200, json: OpenCodeFixtures.creditsPaid)
        let credits = try await OpenRouterKeyCheck.credits(key: "FAKE-OPENROUTER-KEY", in: rig.environment)
        #expect(credits == OpenRouterCredits(body: Data(OpenCodeFixtures.creditsPaid.utf8)))
        let request = try #require(rig.parts.http.requests.first)
        #expect(request.method == "GET")
        #expect(request.url == OpenRouterKeyCheck.creditsURL)
        #expect(request.headers == [
            "Authorization": "Bearer FAKE-OPENROUTER-KEY",
            "Accept": "application/json",
            "User-Agent": ProviderEnvironment.defaultUserAgent,
        ])
        #expect(request.body == nil)
    }

    @Test func theAnswerCarriesTheCreditOfAnAcceptedKey() async throws {
        let rig = OpenCodeRig()
        rig.answerKey(status: 200, json: OpenCodeFixtures.freeTierKey)
        rig.answerCredits(status: 200, json: OpenCodeFixtures.creditsFree)
        let answer = try await OpenRouterKeyCheck.answer(key: "FAKE-OPENROUTER-KEY", in: rig.environment)
        guard case .allowance(let allowance, let credits) = answer else {
            Issue.record("The answer was \(answer), not an allowance.")
            return
        }
        #expect(allowance.isFreeTier == true)
        #expect(credits?.remainingUSD == 0)
        #expect(rig.parts.http.requests.count == 2)
    }

    @Test func aCreditsAnswerThatIsNotReadableIsNoCredit() async throws {
        for (status, json) in [(200, "not json"), (200, "{\"data\":{}}"), (500, "{}"), (403, "{}")] {
            let rig = OpenCodeRig()
            rig.answerCredits(status: status, json: json)
            let credits = try await OpenRouterKeyCheck.credits(key: "FAKE-OPENROUTER-KEY", in: rig.environment)
            #expect(credits == nil, "HTTP \(status)")
        }
    }

    @Test func aTransportFailureOfTheCreditsRequestIsNoCredit() async throws {
        let rig = OpenCodeRig()
        // No route answers the credits request, so the fake fails it as a transport error.
        let credits = try await OpenRouterKeyCheck.credits(key: "FAKE-OPENROUTER-KEY", in: rig.environment)
        #expect(credits == nil)
    }

    @Test func aCancelledCreditsRequestThrowsCancellation() async {
        let rig = OpenCodeRig()
        rig.parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits") { _ in
            throw CancellationError()
        }
        do {
            _ = try await OpenRouterKeyCheck.credits(key: "FAKE-OPENROUTER-KEY", in: rig.environment)
            Issue.record("A cancelled credits request returned a credit.")
        } catch is CancellationError {
            // Expected: a cancelled refresh is not recorded as a failed credit.
        } catch {
            Issue.record("A cancelled credits request threw \(type(of: error)).")
        }
    }

    // MARK: The allowance of each fixture

    @Test func theFreeTierFixtureGivesItsFreeRequestsAndItsPlan() throws {
        let allowance = try #require(OpenRouterAllowance(body: Data(OpenCodeFixtures.freeTierKey.utf8)))
        #expect(allowance.isFreeTier == true)
        #expect(allowance.freeRequests == OpenRouterAllowance.FreeRequests(used: 12, limit: 50, remaining: 38))
        #expect(allowance.budget?.limitUSD == 0)
        #expect(allowance.budget?.resetInterval == nil)
        #expect(allowance.budget?.resetsAt == nil)
    }

    @Test func theBudgetFixtureGivesItsFreeRequestsItsBudgetAndItsPlan() throws {
        let allowance = try #require(OpenRouterAllowance(body: Data(OpenCodeFixtures.budgetKey.utf8)))
        #expect(allowance.isFreeTier == false)
        #expect(allowance.freeRequests == OpenRouterAllowance.FreeRequests(used: 0, limit: 1000, remaining: 1000))
        #expect(allowance.budget == OpenRouterAllowance.Budget(
            limitUSD: 20,
            spendUSD: 6.25,
            remainingUSD: 13.75,
            resetInterval: "weekly",
            resetsAt: Date(timeIntervalSince1970: 1_792_368_000)
        ))
    }

    @Test func aBodyWithoutADataObjectIsNoAllowance() {
        #expect(OpenRouterAllowance(body: Data("{}".utf8)) == nil)
        #expect(OpenRouterAllowance(body: Data("not json".utf8)) == nil)
        #expect(OpenRouterAllowance(body: Data("{\"data\":[]}".utf8)) == nil)
    }

    @Test func aMissingFigureDropsOnlyItsOwnPart() throws {
        let allowance = try #require(OpenRouterAllowance(body: Data("{\"data\":{\"is_free_tier\":true}}".utf8)))
        #expect(allowance.isFreeTier == true)
        #expect(allowance.freeRequests == nil)
        #expect(allowance.budget == nil)
    }

    @Test func aFreeRequestsCountWithoutALimitIsAbsent() throws {
        let body = "{\"data\":{\"free_model_daily_requests\":{\"used\":3,\"remaining\":47}}}"
        let allowance = try #require(OpenRouterAllowance(body: Data(body.utf8)))
        #expect(allowance.freeRequests == nil)
    }

    @Test func aBudgetWithoutOptionalFiguresKeepsItsLimit() throws {
        let body = "{\"data\":{\"effective_budget\":{\"limit_usd\":5}}}"
        let allowance = try #require(OpenRouterAllowance(body: Data(body.utf8)))
        #expect(allowance.budget == OpenRouterAllowance.Budget(
            limitUSD: 5,
            spendUSD: nil,
            remainingUSD: nil,
            resetInterval: nil,
            resetsAt: nil
        ))
    }

    // MARK: The credits of each fixture

    @Test func theFreeCreditsFixtureHasNothingLoadedAndNothingLeft() throws {
        let credits = try #require(OpenRouterCredits(body: Data(OpenCodeFixtures.creditsFree.utf8)))
        #expect(credits.totalCreditsUSD == 0)
        #expect(credits.totalUsageUSD == 0.02373495)
        #expect(credits.remainingUSD == 0)
    }

    @Test func thePaidCreditsFixtureShowsWhatIsLeft() throws {
        let credits = try #require(OpenRouterCredits(body: Data(OpenCodeFixtures.creditsPaid.utf8)))
        #expect(credits.totalCreditsUSD == 25)
        #expect(credits.totalUsageUSD == 7.5)
        #expect(credits.remainingUSD == 17.5)
    }

    @Test func aCreditsBodyWithoutItsFiguresIsNoCredit() {
        #expect(OpenRouterCredits(body: Data("{}".utf8)) == nil)
        #expect(OpenRouterCredits(body: Data("not json".utf8)) == nil)
        #expect(OpenRouterCredits(body: Data("{\"data\":{\"total_credits\":5}}".utf8)) == nil)
        #expect(OpenRouterCredits(body: Data("{\"data\":{\"total_usage\":5}}".utf8)) == nil)
    }
}
