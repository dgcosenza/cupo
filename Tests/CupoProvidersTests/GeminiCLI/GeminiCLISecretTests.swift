import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// No failure the provider throws may carry a token, a client identifier or a client secret.
@Suite struct GeminiCLISecretTests {
    private let provider = GeminiCLIProvider()

    /// The values a message must never contain: the fixture tokens and the fake OAuth client.
    private let secrets = [
        GeminiCLIFixtures.accessToken,
        GeminiCLIFixtures.refreshToken,
        GeminiCLIFixtures.renewedAccessToken,
        GeminiCLIFixtures.idToken,
        GeminiCLIFixtures.clientID,
        GeminiCLIFixtures.clientSecret,
    ]

    private var validOAuth: String {
        GeminiCLIFixtures.oauthCredsExpiring(
            atMilliseconds: GeminiCLIFixtures.milliseconds(TestEnvironment.referenceNow.addingTimeInterval(3_600)))
    }

    /// Runs `fetchUsage` on a machine built from the given pieces and returns the error it throws, if any.
    private func outcome(
        oauth: String = GeminiCLIFixtures.oauthCreds,
        script: String = GeminiCLIFixtures.clientScript(),
        token: (status: Int, json: String) = (200, GeminiCLIFixtures.tokenRefresh),
        load: (status: Int, json: String) = (200, GeminiCLIFixtures.loadCodeAssist),
        quota: (status: Int, json: String) = (200, GeminiCLIFixtures.retrieveUserQuota)
    ) async -> ProviderError? {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts, contents: oauth)
        GeminiCLIFixtures.installCLI(in: parts, script: script)
        GeminiCLIFixtures.routeAPI(in: parts, token: token, load: load, quota: quota)
        return await GeminiCLIFixtures.providerFailure {
            try await provider.fetchUsage(for: GeminiCLIFixtures.account(), in: parts.environment)
        }
    }

    /// Failures whose responses and files echo the secrets, so that a careless message would leak them.
    private func failures() async -> [ProviderError?] {
        [
            await outcome(token: (400, #"{"error":"invalid_grant","refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN"}"#)),
            await outcome(token: (200, #"{"access_token":42,"echo":"FAKE-GOOGLE-REFRESH-TOKEN"}"#)),
            await outcome(token: (200, "not json FAKE-GOOGLE-REFRESH-TOKEN FAKE-OAUTH-CLIENT-SECRET")),
            await outcome(oauth: validOAuth, load: (401, "FAKE-GOOGLE-ACCESS-TOKEN FAKE-ID-TOKEN")),
            await outcome(load: (500, "FAKE-GOOGLE-ACCESS-TOKEN")),
            await outcome(load: (418, "FAKE-GOOGLE-ACCESS-TOKEN")),
            await outcome(quota: (403, "FAKE-ID-TOKEN FAKE-GOOGLE-REFRESH-TOKEN")),
            await outcome(oauth: #"{"access_token":"FAKE-GOOGLE-ACCESS-TOKEN","refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN","#),
            await outcome(script: #"const OAUTH_CLIENT_ID = "FAKE-OAUTH-CLIENT-ID.apps.googleusercontent.com"#
                + "\nconst OAUTH_CLIENT_SECRET = \"FAKE-OAUTH-CLIENT-SECRET"),
        ]
    }

    @Test func everyThrownMessageIsFreeOfTheSecrets() async {
        let errors = await failures().compactMap { $0 }
        #expect(errors.count == 9)
        for error in errors {
            for secret in secrets {
                #expect(!error.message.contains(secret))
                #expect(!String(describing: error).contains(secret))
            }
        }
    }
}
