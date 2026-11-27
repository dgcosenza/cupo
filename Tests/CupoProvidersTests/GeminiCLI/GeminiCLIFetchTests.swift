import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// `fetchUsage` end to end over the fakes: the sign-in files, the renewal, the three requests and the mapping.
@Suite struct GeminiCLIFetchTests {
    private let provider = GeminiCLIProvider()
    private let tokenURL = "https://oauth2.googleapis.com/token"
    private let loadURL = "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist"
    private let quotaURL = "https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuota"

    /// A machine with the CLI installed and the three endpoints answering with the fixtures, except that
    /// `load` replaces the `loadCodeAssist` answer. Routes are registered once, because the first match wins.
    private func machine(oauth: String = GeminiCLIFixtures.oauthCreds, load: String = GeminiCLIFixtures.loadCodeAssist) -> TestParts {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts, contents: oauth)
        GeminiCLIFixtures.installCLI(in: parts)
        GeminiCLIFixtures.routeAPI(in: parts, load: (200, load))
        return parts
    }

    private func fetch(_ parts: TestParts, settings: [String: String] = [:]) async throws -> ProviderReading {
        try await provider.fetchUsage(for: GeminiCLIFixtures.account(settings: settings), in: parts.environment)
    }

    private func bodyText(_ request: HTTPRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    private var sessionMilliseconds: Int {
        GeminiCLIFixtures.milliseconds(TestEnvironment.referenceNow.addingTimeInterval(3_600))
    }

    // MARK: Happy path

    @Test func fixturesMapToTheReadingTheSpecificationDescribes() async throws {
        let parts = machine()
        parts.files.setFile(GeminiCLIFixtures.geminiHome.appendingPathComponent("google_accounts.json"),
                            #"{"active":"\#(GeminiCLIFixtures.accountEmail)","old":[]}"#)
        let reading = try await fetch(parts)

        #expect(reading.planName == "Google AI Pro")
        #expect(reading.accountLabel == GeminiCLIFixtures.accountEmail)
        #expect(reading.facts.isEmpty)
        #expect(reading.source == .liveAPI)
        #expect(reading.dataAsOf == nil)

        let windows = reading.windows
        #expect(windows.map(\.id) == [
            "model:gemini-2.5-pro", "model:gemini-2.5-flash", "model:gemini-3-pro-preview", "model:gemini-2.5-flash-lite",
        ])
        #expect(windows.map(\.title) == ["Gemini 2.5 Pro", "Gemini 2.5 Flash", "Gemini 3 Pro Preview", "Gemini 2.5 Flash Lite"])
        #expect(windows.map(\.kind) == [.daily, .daily, .daily, .daily])
        #expect(windows.map(\.duration) == [86_400, 86_400, 86_400, 86_400])
        #expect(windows.allSatisfy { $0.resetsAt == Date(timeIntervalSince1970: 1_791_788_400) })
        #expect(windows.allSatisfy { $0.group == nil && $0.isDisabled == false && $0.note == nil })
        let used = windows.map(\.usedFraction)
        #expect(used.count == 4)
        #expect(abs(used[0] - 0.07) < 1e-9)
        #expect(used[1] == 0)
        #expect(abs(used[2] - 0.6) < 1e-9)
        #expect(used[3] == 1)
    }

    @Test func noGoogleAccountsFileMeansNoAccountLabel() async throws {
        let reading = try await fetch(machine())
        #expect(reading.accountLabel == nil)
        #expect(reading.planName == "Google AI Pro")
    }

    @Test func requestsGoToTheThreeAllowedEndpointsInOrder() async throws {
        let parts = machine()
        _ = try await fetch(parts)
        #expect(parts.http.requests.map { $0.url.absoluteString } == [tokenURL, loadURL, quotaURL])
    }

    // MARK: Exact requests

    @Test func tokenRequestIsTheDocumentedFormPost() async throws {
        let parts = machine()
        _ = try await fetch(parts)
        let request = try #require(parts.http.requests.first)
        #expect(request.method == "POST")
        #expect(request.headers == [
            "Accept": "application/json",
            "Content-Type": "application/x-www-form-urlencoded",
            "User-Agent": ProviderEnvironment.defaultUserAgent,
        ])
        #expect(bodyText(request) == "grant_type=refresh_token&client_id=\(GeminiCLIFixtures.clientID)&client_secret=\(GeminiCLIFixtures.clientSecret)&refresh_token=\(GeminiCLIFixtures.refreshToken)")
    }

    @Test func codeAssistRequestsCarryTheRenewedTokenAndTheDocumentedBodies() async throws {
        let parts = machine()
        _ = try await fetch(parts)
        let calls = Array(parts.http.requests.dropFirst())
        #expect(calls.count == 2)

        let load = try #require(calls.first)
        #expect(load.method == "POST")
        #expect(load.headers == [
            "Accept": "application/json",
            "Authorization": "Bearer \(GeminiCLIFixtures.renewedAccessToken)",
            "Content-Type": "application/json",
            "User-Agent": ProviderEnvironment.defaultUserAgent,
        ])
        #expect(bodyText(load) == #"{"metadata":{"ideType":"IDE_UNSPECIFIED","platform":"PLATFORM_UNSPECIFIED","pluginType":"GEMINI"}}"#)

        let quota = try #require(calls.last)
        #expect(quota.method == "POST")
        #expect(quota.headers["Authorization"] == "Bearer \(GeminiCLIFixtures.renewedAccessToken)")
        #expect(bodyText(quota) == #"{"project":"example-project-123456"}"#)
    }

    @Test func everyRequestCarriesTheEnvironmentsUserAgent() async throws {
        let parts = machine()
        let environment = ProviderEnvironment(
            http: parts.http,
            files: parts.files,
            keychain: parts.keychain,
            processes: parts.processes,
            homeDirectory: TestEnvironment.home,
            now: { parts.clock.now },
            userAgent: "Cupo-Test/9.9"
        )
        _ = try await provider.fetchUsage(for: GeminiCLIFixtures.account(), in: environment)
        #expect(parts.http.requests.count == 3)
        #expect(parts.http.requests.allSatisfy { $0.headers["User-Agent"] == "Cupo-Test/9.9" })
    }

    @Test func noRequestGoesToAnotherHostOrToAnOnboardingEndpoint() async throws {
        let parts = machine()
        _ = try await fetch(parts)
        let hosts = Set(parts.http.requests.compactMap { $0.url.host })
        #expect(hosts == ["oauth2.googleapis.com", "cloudcode-pa.googleapis.com"])
        #expect(parts.http.requests.allSatisfy { !$0.url.absoluteString.contains("onboard") })
    }

    // MARK: Renewal in memory

    @Test func renewedTokenIsNeverWrittenBackToTheCLIFile() async throws {
        let parts = machine()
        let file = GeminiCLIFixtures.geminiHome.appendingPathComponent("oauth_creds.json")
        let before = try parts.files.contents(of: file)
        _ = try await fetch(parts)
        let after = try parts.files.contents(of: file)
        #expect(after == before)
        #expect(!String(decoding: after, as: UTF8.self).contains(GeminiCLIFixtures.renewedAccessToken))
    }

    @Test func validStoredSessionIsUsedWithoutRenewal() async throws {
        let parts = machine(oauth: GeminiCLIFixtures.oauthCredsExpiring(atMilliseconds: sessionMilliseconds))
        _ = try await fetch(parts)
        #expect(parts.http.requests.map { $0.url.absoluteString } == [loadURL, quotaURL])
        #expect(parts.http.requests.allSatisfy { $0.headers["Authorization"] == "Bearer \(GeminiCLIFixtures.accessToken)" })
    }

    @Test func expiryWithinSixtySecondsCountsAsExpired() async throws {
        let edge = TestEnvironment.referenceNow.addingTimeInterval(60)
        let parts = machine(oauth: GeminiCLIFixtures.oauthCredsExpiring(atMilliseconds: GeminiCLIFixtures.milliseconds(edge)))
        _ = try await fetch(parts)
        #expect(parts.http.requests.first?.url.absoluteString == tokenURL)
    }

    @Test func expiryJustOutsideSixtySecondsIsStillValid() async throws {
        let later = TestEnvironment.referenceNow.addingTimeInterval(61)
        let parts = machine(oauth: GeminiCLIFixtures.oauthCredsExpiring(atMilliseconds: GeminiCLIFixtures.milliseconds(later)))
        _ = try await fetch(parts)
        #expect(parts.http.requests.map { $0.url.absoluteString } == [loadURL, quotaURL])
    }

    @Test func expiryDateIsReadAsUnixMillisecondsNotSeconds() async throws {
        // One hour after the reference time written in seconds: read as milliseconds it lies in 1970, so it is expired.
        let inSeconds = Int(TestEnvironment.referenceNow.addingTimeInterval(3_600).timeIntervalSince1970)
        let parts = machine(oauth: GeminiCLIFixtures.oauthCredsExpiring(atMilliseconds: inSeconds))
        _ = try await fetch(parts)
        #expect(parts.http.requests.first?.url.absoluteString == tokenURL)
    }

    @Test func missingExpiryIsNotTreatedAsExpired() async throws {
        let withoutExpiry = GeminiCLIFixtures.oauthCreds.replacingOccurrences(of: #""expiry_date":1783720355616,"#, with: "")
        let parts = machine(oauth: withoutExpiry)
        _ = try await fetch(parts)
        #expect(parts.http.requests.map { $0.url.absoluteString } == [loadURL, quotaURL])
    }

    @Test func missingStoredAccessTokenIsRenewedFromTheRefreshToken() async throws {
        let withoutAccess = GeminiCLIFixtures.oauthCreds.replacingOccurrences(of: #""access_token":"FAKE-GOOGLE-ACCESS-TOKEN","#, with: "")
        let parts = machine(oauth: withoutAccess.replacingOccurrences(of: "1783720355616", with: String(sessionMilliseconds)))
        _ = try await fetch(parts)
        #expect(parts.http.requests.first?.url.absoluteString == tokenURL)
        #expect(parts.http.requests.dropFirst().allSatisfy { $0.headers["Authorization"] == "Bearer \(GeminiCLIFixtures.renewedAccessToken)" })
    }

    // MARK: Account states that stop the fetch

    @Test func noTierStopsAfterLoadAndNeverOnboards() async throws {
        let parts = machine(load: GeminiCLIFixtures.loadCodeAssistNoTier)
        let error = await GeminiCLIFixtures.providerFailure { try await fetch(parts) }
        #expect(error == .unavailable(GeminiCLIMessage.noPlan))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [tokenURL, loadURL])
    }

    @Test func projectGivenAsAnObjectIsUsedForTheQuotaRequest() async throws {
        let objectProject = GeminiCLIFixtures.loadCodeAssist.replacingOccurrences(
            of: #""cloudaicompanionProject":"example-project-123456""#,
            with: #""cloudaicompanionProject":{"id":"project-object-7"}"#)
        let parts = machine(load: objectProject)
        _ = try await fetch(parts)
        let quota = try #require(parts.http.requests.last)
        #expect(bodyText(quota) == #"{"project":"project-object-7"}"#)
    }

    @Test func missingProjectStopsBeforeTheQuotaRequest() async throws {
        let noProject = GeminiCLIFixtures.loadCodeAssist.replacingOccurrences(
            of: #""cloudaicompanionProject":"example-project-123456","#, with: "")
        let parts = machine(load: noProject)
        let error = await GeminiCLIFixtures.providerFailure { try await fetch(parts) }
        #expect(error == .unavailable(GeminiCLIMessage.noProject))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [tokenURL, loadURL])
    }

    // MARK: Settings overrides

    @Test func homePathOverrideReadsOnlyThatFolderAndExpandsTheTilde() async throws {
        let alternate = TestEnvironment.home.appendingPathComponent("alt-gemini", isDirectory: true)
        let parts = TestEnvironment.make()
        let alternateOAuth = GeminiCLIFixtures.oauthCreds.replacingOccurrences(
            of: "FAKE-GOOGLE-REFRESH-TOKEN", with: "FAKE-ALTERNATE-REFRESH-TOKEN")
        GeminiCLIFixtures.installSignIn(in: parts, contents: alternateOAuth, home: alternate)
        parts.files.setFile(alternate.appendingPathComponent("google_accounts.json"), #"{"active":"alt@example.com"}"#)
        GeminiCLIFixtures.installCLI(in: parts)
        GeminiCLIFixtures.routeAPI(in: parts)

        let reading = try await fetch(parts, settings: [ProviderSettingKey.homePath: "  ~/alt-gemini  "])
        #expect(reading.accountLabel == "alt@example.com")
        let token = try #require(parts.http.requests.first)
        #expect(bodyText(token).contains("refresh_token=FAKE-ALTERNATE-REFRESH-TOKEN"))
    }

    @Test func anOverrideWithoutASignInFailsEvenWhenTheDefaultHomeHasOne() async {
        let parts = machine()
        let error = await GeminiCLIFixtures.providerFailure {
            try await fetch(parts, settings: [ProviderSettingKey.homePath: "~/empty-gemini"])
        }
        #expect(error == .notInstalled(GeminiCLIMessage.notSignedIn))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func cliPathOverrideIsUsedInsteadOfTheLocatedExecutable() async throws {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts)
        // The executable found on the search path names a different client, which must not be used.
        let located = URL(fileURLWithPath: "/opt/homebrew/lib/node_modules/@google/other/dist/index.js")
        parts.files.setFile(located, GeminiCLIFixtures.clientScript(id: "WRONG-CLIENT", secret: "WRONG-SECRET"))
        parts.processes.setTool("gemini", at: located)
        // The configured executable is itself the script that names the client.
        let configured = TestEnvironment.home.appendingPathComponent("custom-gemini/dist/gemini.js")
        parts.files.setFile(configured, GeminiCLIFixtures.clientScript(id: "CONFIGURED-CLIENT", secret: "CONFIGURED-SECRET"))
        GeminiCLIFixtures.routeAPI(in: parts)

        _ = try await fetch(parts, settings: [ProviderSettingKey.cliPath: "~/custom-gemini/dist/gemini.js"])
        let token = try #require(parts.http.requests.first)
        #expect(bodyText(token).contains("client_id=CONFIGURED-CLIENT&client_secret=CONFIGURED-SECRET"))
        #expect(!bodyText(token).contains("WRONG"))
    }

    @Test func blankOverridesFallBackToTheDefaults() async throws {
        let parts = machine()
        let reading = try await fetch(parts, settings: [ProviderSettingKey.homePath: "   ", ProviderSettingKey.cliPath: ""])
        #expect(reading.planName == "Google AI Pro")
        #expect(parts.http.requests.count == 3)
    }
}
