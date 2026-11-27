import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Malformed and unexpected provider data. Each input yields a defined `ProviderError` or a degraded reading, never a crash.
@Suite struct ClaudeCodeRobustnessTests {
    private let noLimits = ProviderError.unavailable("This Claude account reports no usage limits.")
    private let unreadable = ProviderError.invalidResponse("Claude Code sent a response Cupo could not read.")
    private let expired = ProviderError.needsAuthentication("Claude Code’s session has expired. Open Claude Code to renew it.")

    private func reading(_ json: String) throws -> ProviderReading {
        try ClaudeCodeUsageMapper.reading(from: Data(json.utf8), planName: nil)
    }

    private func mappingError(_ json: String) -> (any Error)? {
        do {
            _ = try ClaudeCodeUsageMapper.reading(from: Data(json.utf8), planName: nil)
            return nil
        } catch {
            return error
        }
    }

    // MARK: values of the wrong shape

    @Test func limitsThatIsAnObjectInsteadOfAnArrayIsIgnored() {
        let error = mappingError(#"{"limits":{"kind":"session","group":"session","percent":10}}"#)
        #expect((error as? ProviderError) == noLimits)
    }

    @Test func limitsEntriesThatAreNotObjectsAreSkipped() throws {
        let value = try reading(#"{"limits":[7,"session",null,[],{"kind":"weekly_all","group":"weekly","percent":25,"resets_at":"2026-10-18T07:59:59Z"}]}"#)
        #expect(value.windows.map(\.id) == ["weekly"])
        #expect(value.windows.map(\.usedFraction) == [0.25])
    }

    @Test func standardFieldsThatAreArraysOrStringsProduceNoWindow() {
        let error = mappingError(#"{"five_hour":[{"utilization":5}],"seven_day":"10","limits":[]}"#)
        #expect((error as? ProviderError) == noLimits)
    }

    @Test func limitsFieldsOfTheWrongTypeAreSkippedOrReadAsAbsent() throws {
        // A boolean percent is skipped, a numeric kind and scope name no window, and numeric text is read as its number.
        let value = try reading(#"{"limits":[{"kind":"session","group":"session","percent":true},{"kind":5,"group":"weekly","percent":10,"scope":7},{"kind":"weekly_all","group":"weekly","percent":"50"}]}"#)
        #expect(value.windows.map(\.id) == ["weekly"])
        #expect(value.windows.map(\.usedFraction) == [0.5])
    }

    @Test func aWeeklyEntryWithoutAKindIsNamedByItsScope() throws {
        let value = try reading(#"{"limits":[{"group":"weekly","percent":30,"scope":"sonnet"}]}"#)
        #expect(value.windows.map(\.id) == ["weekly_sonnet"])
        #expect(value.windows.map(\.title) == ["Weekly · Sonnet"])
    }

    @Test func extraFieldsOfAnyTypeAreIgnored() throws {
        let value = try reading(#"{"five_hour":{"utilization":3,"resets_at":"2026-10-11T20:49:59Z","extra":[1,{"a":null}]},"seven_day":null,"zzz":true,"extra_usage":[1,2]}"#)
        #expect(value.windows.map(\.id) == ["five_hour"])
        #expect(value.facts.isEmpty)
    }

    // MARK: numbers out of range or not finite

    @Test func nonFiniteUtilizationTextProducesNoWindow() {
        let error = mappingError(#"{"five_hour":{"utilization":"NaN"},"seven_day":{"utilization":"inf"},"seven_day_opus":{"utilization":"-inf"}}"#)
        #expect((error as? ProviderError) == noLimits)
    }

    @Test func aUtilizationThatOverflowsDoubleProducesNoWindow() {
        let error = mappingError(#"{"five_hour":{"utilization":1e400}}"#)
        #expect((error as? ProviderError) == noLimits)
    }

    @Test func resetTimesFarOutsideTheCalendarDoNotTrap() throws {
        let value = try reading(#"{"five_hour":{"utilization":10,"resets_at":1e308},"seven_day":{"utilization":20,"resets_at":-1}}"#)
        #expect(value.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(value.windows.map(\.usedFraction) == [0.1, 0.2])
        #expect(value.windows.first?.resetsAt != nil)
        #expect(value.windows.last?.resetsAt?.timeIntervalSince1970 == -1)
    }

    @Test func aNegativeExtraUsageUtilizationIsNotShownAsAPercentage() throws {
        let value = try reading(#"{"five_hour":{"utilization":1,"resets_at":"2026-10-11T20:49:59Z"},"extra_usage":{"is_enabled":true,"utilization":-5}}"#)
        #expect(value.facts == [UsageFact(label: "Extra usage", value: "Enabled")])
    }

    @Test func aHugeNegativeExtraUsageUtilizationSaysEnabled() throws {
        let value = try reading(#"{"five_hour":{"utilization":1,"resets_at":"2026-10-11T20:49:59Z"},"extra_usage":{"is_enabled":true,"utilization":-1e308}}"#)
        #expect(value.facts == [UsageFact(label: "Extra usage", value: "Enabled")])
    }

    @Test func aDeeplyNestedBodyIsUnreadableRatherThanACrash() {
        let nested = String(repeating: "[", count: 500) + String(repeating: "]", count: 500)
        #expect((mappingError(nested) as? ProviderError) == unreadable)
    }

    // MARK: sign-ins with unexpected values

    @Test func aSignInWhoseFieldsHaveTheWrongTypesStillReadsWithoutAPlan() async throws {
        let parts = TestEnvironment.make()
        let secret = #"{"claudeAiOauth":{"accessToken":"FAKE-CLAUDE-ACCESS-TOKEN","expiresAt":"never","subscriptionType":7,"rateLimitTier":[1]}}"#
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: secret)
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(200, body: ClaudeCodeFixtures.usageMain) }

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.planName == nil)
        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        // Text that is not a number is no expiry, so the session is used without a renewal.
        #expect(ClaudeCodeTestSupport.claudeRuns(parts).isEmpty)
    }

    @Test func aFarFutureExpiryIsAUsableSession() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(expiresAt: 1_000_000_000_000_000_000))
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(200, body: ClaudeCodeFixtures.usageMain) }

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(ClaudeCodeTestSupport.claudeRuns(parts).isEmpty)
    }

    @Test func aFarPastExpiryIsExpiredAndNoRequestIsSent() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(expiresAt: -1_000_000_000_000_000_000))
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(200, body: ClaudeCodeFixtures.usageMain) }

        let error = await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }

        #expect((error as? ProviderError) == expired)
        #expect(parts.http.requests.isEmpty)
    }

    @Test func aBlankCredentialsPathSettingIsIgnoredAndTheKeychainIsUsed() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(accessToken: "FAKE-CLAUDE-KEYCHAIN-TOKEN"))
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(200, body: ClaudeCodeFixtures.usageMain) }

        _ = try await ClaudeCodeTestSupport.fetch(parts, settings: [ProviderSettingKey.credentialsPath: "   "])

        #expect(parts.http.requests.map(ClaudeCodeTestSupport.bearerToken) == ["FAKE-CLAUDE-KEYCHAIN-TOKEN"])
        #expect(parts.keychain.lookupCount == 1)
    }
}
