import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Finding the CLI’s public OAuth client on disk, and the form body of the renewal request.
@Suite struct GeminiCLIRenewalTests {
    private let provider = GeminiCLIProvider()
    private let dist = URL(fileURLWithPath: "/opt/homebrew/lib/node_modules/@google/gemini-cli/dist")

    private func discover(_ parts: TestParts, cliPath: String? = nil) -> (id: String, secret: String)? {
        GeminiCLIClientDiscovery.oauthClient(cliPath: cliPath, environment: parts.environment)
    }

    /// The CLI installed with a launcher script that names no client, so that the test decides where the client is.
    private func bareCLI() -> TestParts {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installCLI(in: parts, script: "console.log('launcher');")
        return parts
    }

    // MARK: Locating the client

    @Test func symlinkedExecutableLeadsToTheClientBesideItsScript() {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installCLI(in: parts)
        let client = discover(parts)
        #expect(client?.id == GeminiCLIFixtures.clientID)
        #expect(client?.secret == GeminiCLIFixtures.clientSecret)
    }

    @Test func onlyADirectScriptThatNamesBothValuesIsUsed() {
        let parts = bareCLI()
        parts.files.setFile(dist.appendingPathComponent("a.js"), #"const OAUTH_CLIENT_ID = "ID-ONLY-A";"#)
        parts.files.setFile(dist.appendingPathComponent("b.js"), #"const OAUTH_CLIENT_SECRET = "SECRET-ONLY-B";"#)
        parts.files.setFile(dist.appendingPathComponent("c.txt"), GeminiCLIFixtures.clientScript(id: "WRONG-TXT", secret: "WRONG-TXT"))
        parts.files.setFile(dist.appendingPathComponent("sub/d.js"), GeminiCLIFixtures.clientScript(id: "WRONG-SUB", secret: "WRONG-SUB"))
        parts.files.setFile(dist.appendingPathComponent("gemini.js"), GeminiCLIFixtures.clientScript(id: "RIGHT-ID", secret: "RIGHT-SECRET"))
        let client = discover(parts)
        #expect(client?.id == "RIGHT-ID")
        #expect(client?.secret == "RIGHT-SECRET")
    }

    @Test func theBundledCorePackageIsTheFallback() {
        let parts = bareCLI()
        parts.files.setFile(GeminiCLIFixtures.fallbackScript,
                            GeminiCLIFixtures.clientScript(id: "FALLBACK-ID", secret: "FALLBACK-SECRET"))
        let client = discover(parts)
        #expect(client?.id == "FALLBACK-ID")
        #expect(client?.secret == "FALLBACK-SECRET")
    }

    @Test func aScriptBesideTheExecutableWinsOverTheFallback() {
        let parts = bareCLI()
        parts.files.setFile(dist.appendingPathComponent("gemini.js"),
                            GeminiCLIFixtures.clientScript(id: "BESIDE-ID", secret: "BESIDE-SECRET"))
        parts.files.setFile(GeminiCLIFixtures.fallbackScript,
                            GeminiCLIFixtures.clientScript(id: "FALLBACK-ID", secret: "FALLBACK-SECRET"))
        #expect(discover(parts)?.id == "BESIDE-ID")
    }

    @Test func noScriptNamingBothValuesIsNotFound() {
        #expect(discover(bareCLI()) == nil)
    }

    @Test func aMissingExecutableIsNotFound() {
        #expect(discover(TestEnvironment.make()) == nil)
    }

    @Test func aConfiguredExecutableIsUsedInsteadOfTheLocatedOne() {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installCLI(in: parts)
        let configured = TestEnvironment.home.appendingPathComponent("custom/dist/gemini.js")
        parts.files.setFile(configured, GeminiCLIFixtures.clientScript(id: "CONFIGURED-ID", secret: "CONFIGURED-SECRET"))
        #expect(discover(parts, cliPath: "~/custom/dist/gemini.js")?.id == "CONFIGURED-ID")
    }

    @Test func emptyValueIsNotAMatch() {
        let parts = bareCLI()
        parts.files.setFile(dist.appendingPathComponent("gemini.js"),
                            #"const OAUTH_CLIENT_ID = ""; const OAUTH_CLIENT_SECRET = "SECRET";"#)
        #expect(discover(parts) == nil)
    }

    @Test func valueWithoutAClosingQuoteWithinTheLimitIsNotAMatch() {
        let longValue = String(repeating: "x", count: 600)
        let parts = bareCLI()
        parts.files.setFile(dist.appendingPathComponent("gemini.js"),
                            "const OAUTH_CLIENT_ID = \"\(longValue)\";\nconst OAUTH_CLIENT_SECRET = \"SECRET\";")
        #expect(discover(parts) == nil)
    }

    @Test func markersAreFoundInRawBytesThatAreNotUTF8() {
        var bytes = Data([0x00, 0xFF, 0xFE, 0x80])
        bytes.append(Data(GeminiCLIFixtures.clientScript(id: "BYTE-ID", secret: "BYTE-SECRET").utf8))
        bytes.append(contentsOf: [0xC3, 0x28, 0x00])
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installCLI(in: parts, script: "placeholder")
        parts.files.setFile(GeminiCLIFixtures.installedScript, data: bytes)
        let client = discover(parts)
        #expect(client?.id == "BYTE-ID")
        #expect(client?.secret == "BYTE-SECRET")
    }

    // MARK: Renewal request

    @Test func renewalBodyPercentEncodesEachValue() async {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(
            in: parts,
            contents: GeminiCLIFixtures.oauthCreds.replacingOccurrences(of: "FAKE-GOOGLE-REFRESH-TOKEN", with: "FAKE/REFRESH+TOKEN=1"))
        GeminiCLIFixtures.installCLI(in: parts, script: GeminiCLIFixtures.clientScript(id: "ID.apps-1_2~3", secret: "SECRET WITH&SPECIAL=CHARS"))
        parts.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 400, json: "{}")
        _ = await GeminiCLIFixtures.providerFailure {
            try await provider.fetchUsage(for: GeminiCLIFixtures.account(), in: parts.environment)
        }
        let request = parts.http.requests.first
        let body = String(decoding: request?.body ?? Data(), as: UTF8.self)
        #expect(body == "grant_type=refresh_token&client_id=ID.apps-1_2~3&client_secret=SECRET%20WITH%26SPECIAL%3DCHARS&refresh_token=FAKE%2FREFRESH%2BTOKEN%3D1")
    }

    // MARK: Form encoding

    @Test func formEncodingKeepsOnlyTheUnreservedSet() {
        #expect(GeminiCLIFormEncoding.encode("AZaz09-._~") == "AZaz09-._~")
        #expect(GeminiCLIFormEncoding.encode("a/b+c=d&e f") == "a%2Fb%2Bc%3Dd%26e%20f")
        #expect(GeminiCLIFormEncoding.encode("%") == "%25")
        #expect(GeminiCLIFormEncoding.encode("é") == "%C3%A9")
    }

    @Test func formBodyJoinsEncodedPairsWithAmpersands() {
        let body = GeminiCLIFormEncoding.body([(name: "a", value: "1"), (name: "b", value: "x y")])
        #expect(body == "a=1&b=x%20y")
    }
}
