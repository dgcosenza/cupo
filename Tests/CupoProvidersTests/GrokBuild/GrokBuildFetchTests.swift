import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The fetch flow against the fixtures: the exact request, the reading, and the files that a fetch reads.
@Suite struct GrokBuildFetchTests {
    /// A rig with the fixture sign-in and plan cache, and the given billing answer.
    private func fixtureRig(billing: String = GrokBuildFixtures.billing) -> GrokBuildRig {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.write("settings_cache.json", GrokBuildFixtures.settingsCache)
        rig.serveBilling(json: billing)
        return rig
    }

    // MARK: The reading from each fixture

    @Test func theFullFixtureBecomesTheExpectedReading() async throws {
        let rig = fixtureRig()
        let reading = try await rig.reading(for: GrokBuildRig.account())

        #expect(reading.planName == "SuperGrok")
        #expect(reading.accountLabel == "person@example.com")
        #expect(reading.source == .liveAPI)
        #expect(reading.dataAsOf == nil)
        #expect(reading.facts == [
            UsageFact(label: "Usage by product", value: "Grok Build 98% · Grok Tasks 2%"),
            UsageFact(label: "Billing", value: "Shared with your other Grok products"),
        ])
        #expect(reading.windows.count == 1)
        let weekly = try #require(reading.windows.first)
        #expect(weekly.id == "weekly")
        #expect(weekly.kind == .weekly)
        #expect(weekly.title == "Weekly")
        #expect(weekly.group == nil)
        #expect(weekly.usedFraction == 1)
        #expect(GrokBuildRig.sameInstant(weekly.resetsAt, GrokBuildFixtures.periodEnd))
        #expect(weekly.duration == 604_800)
        #expect(weekly.isDisabled == false)
        #expect(weekly.note == nil)
    }

    @Test func thePartialFixtureBecomesTheExpectedReading() async throws {
        let rig = fixtureRig(billing: GrokBuildFixtures.billingPartial)
        let reading = try await rig.reading(for: GrokBuildRig.account())

        #expect(reading.planName == "SuperGrok")
        #expect(reading.accountLabel == "person@example.com")
        #expect(reading.source == .liveAPI)
        #expect(reading.facts == [
            UsageFact(label: "Usage by product", value: "Grok Build 100%"),
            UsageFact(label: "Billing", value: "Shared with your other Grok products"),
        ])
        #expect(reading.windows.count == 1)
        let weekly = try #require(reading.windows.first)
        #expect(weekly.id == "weekly")
        #expect(weekly.usedFraction == 0.47)
        #expect(GrokBuildRig.sameInstant(weekly.resetsAt, GrokBuildFixtures.periodEnd))
        #expect(weekly.duration == 604_800)
    }

    // MARK: The request

    @Test func theBillingRequestIsAGETWithTheBearerKeyAndTheCommonHeaders() async throws {
        let rig = fixtureRig()
        _ = try await rig.reading(for: GrokBuildRig.account())

        let requests = rig.parts.http.requests
        #expect(requests.count == 1)
        let request = try #require(requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://cli-chat-proxy.grok.com/v1/billing?format=credits")
        #expect(request.headers == [
            "Authorization": "Bearer FAKE-GROK-SESSION-KEY",
            "Accept": "application/json",
            "User-Agent": ProviderEnvironment.defaultUserAgent,
        ])
        #expect(request.body == nil)
    }

    @Test func aValidSessionIsUsedWithoutRunningTheCLI() async throws {
        let rig = fixtureRig()
        _ = try await rig.reading(for: GrokBuildRig.account())
        #expect(rig.runs.runs.isEmpty)
    }

    // MARK: The files a fetch reads

    @Test func aFetchReadsOnlyTheSessionAndThePlanCacheOfTheGrokHome() async throws {
        let rig = fixtureRig()
        _ = try await rig.reading(for: GrokBuildRig.account())

        let calls = rig.reads.calls
        #expect(calls.contains("contents /Users/tester/.grok/auth.json"))
        #expect(calls.contains("contents /Users/tester/.grok/settings_cache.json"))
        for call in calls {
            let isAllowed = call.hasSuffix("/.grok/auth.json") || call.hasSuffix("/.grok/settings_cache.json")
            #expect(isAllowed, "The fetch touched \(call).")
        }
    }

    // MARK: Optional details

    @Test func aMissingPlanCacheLeavesThePlanEmptyAndTheReadingIntact() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let reading = try await rig.reading(for: GrokBuildRig.account())
        #expect(reading.planName == nil)
        #expect(reading.accountLabel == "person@example.com")
        #expect(reading.windows.count == 1)
    }

    @Test func aMalformedPlanCacheLeavesThePlanEmptyAndTheReadingIntact() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.write("settings_cache.json", "{ not json")
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let reading = try await rig.reading(for: GrokBuildRig.account())
        #expect(reading.planName == nil)
        #expect(reading.windows.count == 1)
    }

    @Test func aSessionWithoutAnEmailHasNoAccountLabel() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T21:54:33Z", email: ""))
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let reading = try await rig.reading(for: GrokBuildRig.account())
        #expect(reading.accountLabel == nil)
    }

    @Test func theSessionThatExpiresLastIsUsed() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", #"{"https://auth.x.ai::old":{"key":"FAKE-GROK-OLD-KEY","email":"old@example.com","expires_at":"2026-10-11T19:00:00Z"},"https://auth.x.ai::new":{"key":"FAKE-GROK-SESSION-KEY","email":"person@example.com","expires_at":"2026-10-11T21:54:33.889800Z"}}"#)
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let reading = try await rig.reading(for: GrokBuildRig.account())
        #expect(reading.accountLabel == "person@example.com")
        let request = try #require(rig.parts.http.requests.first)
        #expect(request.headers["Authorization"] == "Bearer FAKE-GROK-SESSION-KEY")
    }
}
