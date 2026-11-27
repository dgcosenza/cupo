import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The mapping of payloads with the wrong shape, nulls, extra members and out-of-range numbers. Each one degrades the
/// reading or yields the specified sentence, and none of them may trap.
@Suite struct GeminiCLIMalformedInputTests {
    private let now = TestEnvironment.referenceNow
    /// 2026-10-12T07:00:00Z, the reset time used throughout the quota fixture.
    private let fixtureReset = Date(timeIntervalSince1970: 1_791_788_400)

    private func mapped(_ json: String) throws -> [QuotaWindow] {
        GeminiCLIUsageMapper.windows(fromQuota: try JSONValue.parse(json), now: now)
    }

    /// The error the load mapping throws for `json`. Any other outcome fails the test.
    private func loadError(_ json: String) throws -> ProviderError? {
        do {
            _ = try GeminiCLIUsageMapper.account(fromLoad: JSONValue.parse(json))
            return nil
        } catch let error as ProviderError {
            return error
        }
    }

    // MARK: Quota buckets

    @Test func bucketsOfTheWrongShapeAreSkipped() throws {
        let json = #"{"buckets":[1,"text",null,[],{"modelId":["gemini-2.5-pro"],"remainingFraction":0.5},{"modelId":null,"remainingFraction":0.5},{"modelId":true,"remainingFraction":0.5},{"modelId":"gemini-2.5-flash","remainingFraction":{"value":0.5}},{"modelId":"gemini-3-pro-preview","remainingFraction":0.25}]}"#
        let windows = try mapped(json)
        #expect(windows.map(\.id) == ["model:gemini-3-pro-preview"])
        #expect(windows.first?.title == "Gemini 3 Pro Preview")
        #expect(windows.first?.usedFraction == 0.75)
    }

    @Test func fractionsAndResetTimesOfTheWrongTypeAreTreatedAsMissing() throws {
        let json = #"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":true,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash","remainingFraction":[0.2],"resetTime":null},{"modelId":"gemini-3-pro-preview","remainingFraction":0.4,"resetTime":{"at":"2026-10-12T07:00:00Z"}},{"modelId":"gemini-2.5-flash-lite","remainingFraction":0.6,"resetTime":false}]}"#
        let windows = try mapped(json)
        #expect(windows.map(\.id) == ["model:gemini-2.5-pro", "model:gemini-3-pro-preview", "model:gemini-2.5-flash-lite"])
        let used = windows.map(\.usedFraction)
        #expect(used.count == 3)
        #expect(abs(used[0] - 1) < 1e-9)
        #expect(abs(used[1] - 0.6) < 1e-9)
        #expect(abs(used[2] - 0.4) < 1e-9)
        #expect(windows.map(\.kind) == [.daily, .custom, .custom])
        #expect(windows.map(\.resetsAt) == [fixtureReset, nil, nil])
    }

    @Test func numbersOutOfRangeAreClampedOrTreatedAsMissing() throws {
        let json = #"{"buckets":[{"modelId":"a-model","remainingFraction":1e308,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"b-model","remainingFraction":-1e308,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"c-model","remainingFraction":1e400,"resetTime":"2026-10-13T07:00:00Z"},{"modelId":"d-model","remainingFraction":0.5,"resetTime":1e300},{"modelId":"e-model","remainingFraction":0.5,"resetTime":-1e300}]}"#
        let windows = try mapped(json)
        #expect(windows.map(\.id) == ["model:a-model", "model:b-model", "model:c-model", "model:d-model", "model:e-model"])
        #expect(windows.map(\.usedFraction) == [0, 1, 1, 0.5, 0.5])
        #expect(windows.map(\.kind) == [.daily, .daily, .custom, .custom, .daily])
        #expect(windows[3].resetsAt != nil)
        #expect(windows[4].resetsAt != nil)
    }

    @Test func extraMembersAndNullsDoNotChangeTheMapping() throws {
        let json = #"{"extra":{"nested":[1,2,3]},"nextPageToken":null,"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z","remainingAmount":null,"tokenType":null,"unknown":{"x":true}}]}"#
        let windows = try mapped(json)
        #expect(windows.map(\.id) == ["model:gemini-2.5-pro"])
        #expect(windows.first?.usedFraction == 0.5)
        #expect(windows.first?.resetsAt == fixtureReset)
    }

    @Test func payloadsThatAreNotObjectsGiveNoWindows() throws {
        let shapes = [#"[{"modelId":"gemini-2.5-pro","remainingFraction":0.5}]"#, #""buckets""#, "42", "null", "true"]
        for json in shapes {
            let windows = try mapped(json)
            #expect(windows.isEmpty)
        }
    }

    // MARK: loadCodeAssist

    @Test func aCurrentTierThatIsNotAnObjectIsNoPlan() throws {
        let shapes = [
            #"{"currentTier":"free-tier","cloudaicompanionProject":"p"}"#,
            #"{"currentTier":[{"name":"x"}],"cloudaicompanionProject":"p"}"#,
            #"{"currentTier":7,"cloudaicompanionProject":"p"}"#,
            "[]",
            "null",
        ]
        for json in shapes {
            let error = try loadError(json)
            #expect(error == .unavailable(GeminiCLIMessage.noPlan))
        }
    }

    @Test func aProjectThatIsNotTextOrAnObjectWithTextIdIsNoProject() throws {
        let shapes = [
            #"{"currentTier":{"name":"x"},"cloudaicompanionProject":7}"#,
            #"{"currentTier":{"name":"x"},"cloudaicompanionProject":["p"]}"#,
            #"{"currentTier":{"name":"x"},"cloudaicompanionProject":true}"#,
            #"{"currentTier":{"name":"x"},"cloudaicompanionProject":{"id":7}}"#,
            #"{"currentTier":{"name":"x"},"cloudaicompanionProject":null}"#,
        ]
        for json in shapes {
            let error = try loadError(json)
            #expect(error == .unavailable(GeminiCLIMessage.noProject))
        }
    }

    @Test func aPaidTierThatIsNotAnObjectFallsBackToTheCurrentTier() throws {
        let payload = try JSONValue.parse(#"{"currentTier":{"name":"Plan A"},"paidTier":"gold","cloudaicompanionProject":"p"}"#)
        let loaded = try GeminiCLIUsageMapper.account(fromLoad: payload)
        #expect(loaded.planName == "Plan A")
        #expect(loaded.project == "p")
    }

    @Test func namesThatAreNotTextGiveNoPlan() throws {
        let payload = try JSONValue.parse(#"{"currentTier":{"name":7},"paidTier":{"name":["x"]},"cloudaicompanionProject":"p"}"#)
        let loaded = try GeminiCLIUsageMapper.account(fromLoad: payload)
        #expect(loaded.planName == nil)
        #expect(loaded.project == "p")
    }

    // MARK: Request body

    @Test func aProjectWithJSONSpecialCharactersStaysValidJSON() throws {
        let project = #"odd"project\name/ünï"#
        let body = try #require(GeminiCLIRequests.quotaBody(project: project))
        let decoded = try JSONValue.parse(body)
        #expect(decoded.objectValue?.count == 1)
        #expect(decoded["project"].stringValue == project)
    }
}

/// The request flow fed with sign-in files and answers of the wrong shape or out of range. The reading degrades or the
/// specified sentence is thrown, and no request goes anywhere else.
@Suite struct GeminiCLIMalformedAnswerTests {
    private let provider = GeminiCLIProvider()
    private let tokenURL = "https://oauth2.googleapis.com/token"
    private let loadURL = "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist"
    private let quotaURL = "https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuota"

    /// The CLI installed with the given sign-in file and no endpoint routed.
    private func bare(oauth: String) -> TestParts {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts, contents: oauth)
        GeminiCLIFixtures.installCLI(in: parts)
        return parts
    }

    private func fetch(_ parts: TestParts) async throws -> ProviderReading {
        try await provider.fetchUsage(for: GeminiCLIFixtures.account(), in: parts.environment)
    }

    /// Unix milliseconds one hour after the reference time.
    private var validMilliseconds: Int {
        GeminiCLIFixtures.milliseconds(TestEnvironment.referenceNow.addingTimeInterval(3_600))
    }

    @Test func aNonTextAccessTokenIsTreatedAsMissingAndRenewed() async throws {
        let oauth = #"{"access_token":12345,"refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN","expiry_date":\#(validMilliseconds)}"#
        let parts = bare(oauth: oauth)
        GeminiCLIFixtures.routeAPI(in: parts)
        _ = try await fetch(parts)
        #expect(parts.http.requests.map { $0.url.absoluteString } == [tokenURL, loadURL, quotaURL])
    }

    @Test func aNonTextRefreshTokenWithAnExpiredSessionNeedsSignInWithoutRequests() async {
        let oauth = #"{"access_token":"FAKE-GOOGLE-ACCESS-TOKEN","refresh_token":5,"expiry_date":1783720355616}"#
        let parts = bare(oauth: oauth)
        GeminiCLIFixtures.routeAPI(in: parts)
        let error = await GeminiCLIFixtures.providerFailure { try await fetch(parts) }
        #expect(error == .needsAuthentication(GeminiCLIMessage.sessionExpired))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func anOutOfRangeExpiryIsNotAKnownExpiry() async throws {
        let oauth = #"{"access_token":"FAKE-GOOGLE-ACCESS-TOKEN","refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN","expiry_date":1e400}"#
        let parts = bare(oauth: oauth)
        GeminiCLIFixtures.routeAPI(in: parts)
        _ = try await fetch(parts)
        #expect(parts.http.requests.map { $0.url.absoluteString } == [loadURL, quotaURL])
    }

    @Test func aHugeNegativeExpiryIsExpiredAndRenewed() async throws {
        let oauth = #"{"access_token":"FAKE-GOOGLE-ACCESS-TOKEN","refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN","expiry_date":-1e300}"#
        let parts = bare(oauth: oauth)
        GeminiCLIFixtures.routeAPI(in: parts)
        _ = try await fetch(parts)
        #expect(parts.http.requests.first?.url.absoluteString == tokenURL)
    }

    @Test func aDeeplyNestedAnswerIsInvalidAndDoesNotCrash() async {
        let parts = bare(oauth: GeminiCLIFixtures.oauthCredsExpiring(atMilliseconds: validMilliseconds))
        let nested = String(repeating: "[", count: 5_000) + String(repeating: "]", count: 5_000)
        GeminiCLIFixtures.routeAPI(in: parts, load: (200, nested))
        let error = await GeminiCLIFixtures.providerFailure { try await fetch(parts) }
        #expect(error == .invalidResponse(GeminiCLIMessage.unreadable))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [loadURL])
    }
}

/// The client search over the odd files a CLI folder can hold: a marker at the very end of a file, a value that is not
/// UTF-8, and configured paths that are links, missing or directories.
@Suite struct GeminiCLIClientEdgeTests {
    private let dist = URL(fileURLWithPath: "/opt/homebrew/lib/node_modules/@google/gemini-cli/dist")

    private func discover(_ parts: TestParts, cliPath: String? = nil) -> (id: String, secret: String)? {
        GeminiCLIClientDiscovery.oauthClient(cliPath: cliPath, environment: parts.environment)
    }

    /// The CLI installed with a launcher script that names no client.
    private func bareCLI() -> TestParts {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installCLI(in: parts, script: "console.log('launcher');")
        return parts
    }

    @Test func aMarkerAtTheVeryEndOfTheFileIsNotAMatch() {
        let parts = bareCLI()
        parts.files.setFile(dist.appendingPathComponent("gemini.js"), #"const OAUTH_CLIENT_ID = ""#)
        #expect(discover(parts) == nil)
        parts.files.setFile(dist.appendingPathComponent("gemini.js"),
                            #"const OAUTH_CLIENT_ID = "ID"; const OAUTH_CLIENT_SECRET = ""#)
        #expect(discover(parts) == nil)
    }

    @Test func aValueThatIsNotUTF8IsNotAMatch() {
        var bytes = Data("const OAUTH_CLIENT_ID = \"".utf8)
        bytes.append(contentsOf: [0xFF, 0xFE, 0xC3])
        bytes.append(Data("\";\nconst OAUTH_CLIENT_SECRET = \"SECRET\";".utf8))
        let parts = bareCLI()
        parts.files.setFile(dist.appendingPathComponent("gemini.js"), data: bytes)
        #expect(discover(parts) == nil)
    }

    @Test func aConfiguredLinkIsResolvedBeforeItsFolderIsSearched() {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installCLI(in: parts)
        #expect(discover(parts, cliPath: "/opt/homebrew/bin/gemini")?.id == GeminiCLIFixtures.clientID)
    }

    @Test func aConfiguredPathThatDoesNotExistIsNotFound() {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installCLI(in: parts)
        #expect(discover(parts, cliPath: "/nowhere/gemini") == nil)
    }

    @Test func aConfiguredDirectoryIsNotAnExecutableAndIsNotFound() {
        #expect(discover(bareCLI(), cliPath: "/opt/homebrew/lib/node_modules/@google/gemini-cli") == nil)
    }
}
