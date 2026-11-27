import Foundation
import Testing
import CupoCore
import CupoTestSupport

/// Tests the checked-in xAI definition entirely offline with a marker secret and fake HTTP.
@Suite struct XAIPrepaidBalanceFixtureInterpreterTests {
    private static let fixtureSecret = "xai-fixture-secret-do-not-log"

    @Test func allSevenFixturesMatchReadingsErrorsAndRedactedRequest() async throws {
        let definition = try Self.loadDefinition()
        let directory = Self.repositoryRoot.appendingPathComponent(
            "providers/conformance/xai-prepaid-balance",
            isDirectory: true
        )
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let expectedNames = [
            "auth-failure.json", "invalid.json", "numeric-total.json", "rate-limited.json",
            "server-error.json", "transport-failure.json", "typical.json",
        ]
        #expect(fixtures.map(\.lastPathComponent) == expectedNames)

        var requestExpectationSeen = false
        for url in fixtures {
            let fixture = try XAIPrepaidBalanceFixture.parse(Data(contentsOf: url))
            let http = Self.httpClient(for: fixture.response)
            let outcome = await Self.outcome(
                definition: definition,
                teamID: fixture.teamID,
                secret: Self.fixtureSecret,
                http: http
            )

            switch (fixture.expected, outcome) {
            case (.error(let name, let retryAfter), .failure(let error)):
                #expect(Self.matches(error, name: name, retryAfterSeconds: retryAfter))
                #expect(!error.message.contains(Self.fixtureSecret))
            case (.reading(let expectedFacts), .success(let reading)):
                #expect(reading.facts == expectedFacts)
            default:
                #expect(Bool(false), "\(url.lastPathComponent) returned the wrong result kind")
            }

            let requests = http.requests
            #expect(requests.count == 1)
            for request in requests {
                let expectedURL = try definition.request.url(teamID: fixture.teamID)
                let components = URLComponents(url: request.url, resolvingAgainstBaseURL: false)
                #expect(request.method == "GET")
                #expect(request.url.absoluteString == expectedURL.absoluteString)
                #expect(components?.scheme == "https")
                #expect(components?.host == "management-api.x.ai")
                #expect(components?.user == nil)
                #expect(components?.password == nil)
                #expect(components?.query == nil)
                #expect(components?.fragment == nil)
                #expect(request.body == nil)
                #expect(request.headers == ["Authorization": "Bearer \(Self.fixtureSecret)"])
                #expect(!request.url.absoluteString.contains(Self.fixtureSecret))
            }
            if let expected = fixture.expectedRequests {
                requestExpectationSeen = true
                #expect(expected.count == requests.count)
                let actual = requests.map {
                    Self.redacted($0, id: definition.request.id, secret: Self.fixtureSecret)
                }
                #expect(actual == expected)
            }
        }
        #expect(requestExpectationSeen)
    }

    @Test func definitionPinsMetadataCredentialsSettingRequestAndFactShape() throws {
        let definitionURL = Self.repositoryRoot.appendingPathComponent(
            "providers/definitions/xai-prepaid-balance.json"
        )
        let original = String(decoding: try Data(contentsOf: definitionURL), as: UTF8.self)
        let definition = try XAIPrepaidBalanceDefinition.parse(Data(original.utf8))
        #expect(definition.request.id == "prepaidBalance")
        #expect(
            definition.request.urlTemplate
                == "https://management-api.x.ai/v1/billing/teams/{{setting:teamId}}/prepaid/balance"
        )
        #expect(definition.request.headers == ["Authorization": "Bearer {{secret}}"])
        #expect(
            definition.fact
                == XAIPrepaidBalanceDefinition.Fact(
                    label: "Prepaid credit left",
                    path: "total.val",
                    scale: 0.01,
                    negate: true
                )
        )

        let mutations: [(name: String, json: String)] = [
            ("schema", original.replacingOccurrences(of: #""schema": 1"#, with: #""schema": 2"#)),
            (
                "provider ID",
                original.replacingOccurrences(of: #""id": "xai-prepaid-balance""#, with: #""id": "other""#)
            ),
            (
                "display name",
                original.replacingOccurrences(of: #""displayName": "xAI prepaid credit""#, with: #""displayName": "Other""#)
            ),
            ("vendor", original.replacingOccurrences(of: #""vendor": "xAI""#, with: #""vendor": "Other""#)),
            (
                "summary",
                original.replacingOccurrences(of: "Prepaid API credit left on one xAI team", with: "Other summary")
            ),
            (
                "status",
                original.replacingOccurrences(of: #""status": "experimental""#, with: #""status": "verified""#)
            ),
            (
                "documentation",
                original.replacingOccurrences(
                    of: "https://docs.x.ai/developers/rest-api-reference/management/billing",
                    with: "https://example.invalid/docs"
                )
            ),
            (
                "fallback symbol",
                original.replacingOccurrences(of: #""fallbackSymbol": "creditcard""#, with: #""fallbackSymbol": "bolt""#)
            ),
            ("tint", original.replacingOccurrences(of: ##""tintHex": "#111111""##, with: ##""tintHex": "#222222""##)),
            (
                "usage page",
                original.replacingOccurrences(
                    of: "https://console.x.ai/team/default/billing",
                    with: "https://example.invalid/billing"
                )
            ),
            (
                "secret env key",
                original.replacingOccurrences(of: "XAI_MANAGEMENT_API_KEY", with: "XAI_API_KEY")
            ),
            (
                "setting key",
                original.replacingOccurrences(of: #""key": "teamId""#, with: #""key": "other""#)
            ),
            (
                "setting label",
                original.replacingOccurrences(of: #""label": "Team ID""#, with: #""label": "Other""#)
            ),
            (
                "setting placeholder",
                original.replacingOccurrences(of: #""placeholder": "team-id""#, with: #""placeholder": "team""#)
            ),
            (
                "setting required",
                original.replacingOccurrences(of: #""required": true"#, with: #""required": false"#)
            ),
            (
                "request ID",
                original.replacingOccurrences(of: #""id": "prepaidBalance""#, with: #""id": "balance""#)
            ),
            ("request method", original.replacingOccurrences(of: #""method": "GET""#, with: #""method": "POST""#)),
            (
                "request URL",
                original.replacingOccurrences(of: "{{setting:teamId}}", with: "{{setting:other}}")
            ),
            (
                "authorization template",
                original.replacingOccurrences(
                    of: #""Bearer {{secret}}""#,
                    with: #""Bearer {{secret}}-extra""#
                )
            ),
            (
                "fact label",
                original.replacingOccurrences(
                    of: #""label": "Prepaid credit left""#,
                    with: #""label": "Other balance""#
                )
            ),
            (
                "fact path",
                original.replacingOccurrences(of: #""path": "total.val""#, with: #""path": "total.amount""#)
            ),
            ("scale", original.replacingOccurrences(of: #""scale": 0.01"#, with: #""scale": 1"#)),
            (
                "scale type",
                original.replacingOccurrences(of: #""scale": 0.01"#, with: #""scale": "0.01""#)
            ),
            ("negate", original.replacingOccurrences(of: #""negate": true"#, with: #""negate": false"#)),
            (
                "style",
                original.replacingOccurrences(of: #""style": "currency""#, with: #""style": "number""#)
            ),
            ("currency", original.replacingOccurrences(of: #""currency": "USD""#, with: #""currency": "EUR""#)),
            (
                "unknown top-level field",
                original.replacingOccurrences(of: #""schema": 1,"#, with: #""schema": 1, "future": true,"#)
            ),
        ]

        for mutation in mutations {
            #expect(mutation.json != original, "\(mutation.name) mutation should apply")
            #expect(throws: ProviderError.self) {
                try XAIPrepaidBalanceDefinition.parse(Data(mutation.json.utf8))
            }
        }
    }

    @Test func fixtureParserRejectsEmptyOrNonStringTeamIDAndUnknownFields() throws {
        let fixtureURL = Self.repositoryRoot.appendingPathComponent(
            "providers/conformance/xai-prepaid-balance/typical.json"
        )
        let typical = String(decoding: try Data(contentsOf: fixtureURL), as: UTF8.self)
        let mutations = [
            typical.replacingOccurrences(of: "team-example-0001", with: ""),
            typical.replacingOccurrences(
                of: #""teamId": "team-example-0001""#,
                with: #""teamId": 123"#
            ),
            typical.replacingOccurrences(
                of: #""settings": {"#,
                with: #""settings": {"future": true,"#
            ),
            typical.replacingOccurrences(
                of: #""status": 200"#,
                with: #""status": "200""#
            ),
            typical.replacingOccurrences(
                of: #""body": {"#,
                with: #""bodyText": "also text", "body": {"#
            ),
        ]
        for mutation in mutations {
            #expect(mutation != typical)
            #expect(throws: ProviderError.self) {
                try XAIPrepaidBalanceFixture.parse(Data(mutation.utf8))
            }
        }
    }

    @Test func teamIDPathSegmentEscapesCannotChangeURLStructure() async throws {
        let definition = try Self.loadDefinition()
        let cases = [
            ("team/a", "team%2Fa"),
            ("team?b", "team%3Fb"),
            ("team#c", "team%23c"),
            ("team%d", "team%25d"),
            ("team e", "team%20e"),
            ("team/a?#% b", "team%2Fa%3F%23%25%20b"),
        ]
        for (teamID, encoded) in cases {
            let http = Self.httpClient(
                for: XAIPrepaidBalanceFixture.Response(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"total":{"val":"-100"}}"#.utf8),
                    transportError: false
                )
            )
            let outcome = await Self.outcome(
                definition: definition,
                teamID: teamID,
                secret: Self.fixtureSecret,
                http: http
            )
            guard case .success = outcome else {
                #expect(Bool(false), "A nonempty team ID should be sent as one encoded path segment")
                continue
            }
            #expect(http.requests.count == 1)
            guard let request = http.requests.first else { continue }
            let expectedPath = "/v1/billing/teams/\(encoded)/prepaid/balance"
            let components = URLComponents(url: request.url, resolvingAgainstBaseURL: false)
            #expect(request.url.absoluteString == "https://management-api.x.ai\(expectedPath)")
            #expect(components?.scheme == "https")
            #expect(components?.host == "management-api.x.ai")
            #expect(components?.user == nil)
            #expect(components?.password == nil)
            #expect(components?.percentEncodedPath == expectedPath)
            #expect(components?.query == nil)
            #expect(components?.fragment == nil)
        }
    }

    @Test func totalValAcceptsNumbersAndDecimalStringsThenScalesAndNegates() async throws {
        let definition = try Self.loadDefinition()
        let cases: [(body: String, expected: String)] = [
            (#"{"total":{"val":-1000}}"#, "$10.00"),
            (#"{"total":{"val":"-2550"}}"#, "$25.50"),
            (#"{"total":{"val":2500}}"#, "-$25.00"),
            (#"{"total":{"val":"0"}}"#, "$0.00"),
        ]
        for item in cases {
            let outcome = await Self.outcome(
                definition: definition,
                teamID: "team-example-0001",
                body: item.body
            )
            guard case .success(let reading) = outcome else {
                #expect(Bool(false), "A finite total.val number should produce a USD fact")
                continue
            }
            #expect(
                reading.facts
                    == [XAIPrepaidBalanceFactReading(label: "Prepaid credit left", value: item.expected)]
            )
        }

        let invalidBodies = [
            #"{"total":{"val":true}}"#,
            #"{"total":{"val":"not-money"}}"#,
            #"{"total":{"val":null}}"#,
            #"{"total":{"val":"1e9999"}}"#,
            #"{"total":{}}"#,
        ]
        for body in invalidBodies {
            let outcome = await Self.outcome(
                definition: definition,
                teamID: "team-example-0001",
                body: body
            )
            #expect(Self.isInvalidResponse(outcome))
        }
    }

    @Test func blankAndDotSegmentTeamIDsAndEmptySecretDoNotSendRequests() async throws {
        let definition = try Self.loadDefinition()
        let http = Self.httpClient(
            for: XAIPrepaidBalanceFixture.Response(
                status: 200,
                headers: [:],
                body: Data(#"{"total":{"val":"-100"}}"#.utf8),
                transportError: false
            )
        )
        let blankTeam = await Self.outcome(
            definition: definition,
            teamID: " \n ",
            secret: Self.fixtureSecret,
            http: http
        )
        #expect(Self.isInvalidResponse(blankTeam))
        #expect(http.requests.isEmpty)

        for teamID in [".", ".."] {
            let dotSegment = await Self.outcome(
                definition: definition,
                teamID: teamID,
                secret: Self.fixtureSecret,
                http: http
            )
            #expect(Self.isInvalidResponse(dotSegment))
            #expect(http.requests.isEmpty)
        }

        let emptySecret = await Self.outcome(
            definition: definition,
            teamID: "team-example-0001",
            secret: "",
            http: http
        )
        #expect(Self.isAuthenticationFailure(emptySecret))
        #expect(http.requests.isEmpty)
    }

    @Test func invalidJSONAndUnexpectedStatusesKeepDistinctErrors() async throws {
        let definition = try Self.loadDefinition()
        let invalidJSON = await Self.outcome(
            definition: definition,
            teamID: "team-example-0001",
            status: 200,
            body: "not-json"
        )
        #expect(Self.isInvalidResponse(invalidJSON))

        let notFound = await Self.outcome(
            definition: definition,
            teamID: "team-example-0001",
            status: 404,
            body: "{}"
        )
        #expect(Self.isUnavailable(notFound))

        let serverError = await Self.outcome(
            definition: definition,
            teamID: "team-example-0001",
            status: 500,
            body: "not-json"
        )
        #expect(Self.isNetwork(serverError))
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../", isDirectory: true).standardizedFileURL
    }

    private static func loadDefinition() throws -> XAIPrepaidBalanceDefinition {
        try XAIPrepaidBalanceDefinition.parse(
            Data(contentsOf: repositoryRoot.appendingPathComponent("providers/definitions/xai-prepaid-balance.json"))
        )
    }

    private static func httpClient(for response: XAIPrepaidBalanceFixture.Response) -> FakeHTTPClient {
        let client = FakeHTTPClient()
        client.on("GET", urlContaining: "https://management-api.x.ai/v1/billing/teams/") { _ in
            if response.transportError {
                throw ProviderError.network("Synthetic offline fixture transport error.")
            }
            guard let status = response.status, let body = response.body else {
                throw ProviderError.network("Malformed offline fixture response.")
            }
            return HTTPResponse(status: status, headers: response.headers, body: body)
        }
        return client
    }

    private static func outcome(
        definition: XAIPrepaidBalanceDefinition,
        teamID: String,
        body: String
    ) async -> Result<XAIPrepaidBalanceReading, ProviderError> {
        await outcome(
            definition: definition,
            teamID: teamID,
            status: 200,
            body: body
        )
    }

    private static func outcome(
        definition: XAIPrepaidBalanceDefinition,
        teamID: String,
        status: Int,
        body: String
    ) async -> Result<XAIPrepaidBalanceReading, ProviderError> {
        let response = XAIPrepaidBalanceFixture.Response(
            status: status,
            headers: [:],
            body: Data(body.utf8),
            transportError: false
        )
        return await outcome(
            definition: definition,
            teamID: teamID,
            secret: Self.fixtureSecret,
            http: httpClient(for: response)
        )
    }

    private static func outcome(
        definition: XAIPrepaidBalanceDefinition,
        teamID: String,
        secret: String,
        http: FakeHTTPClient
    ) async -> Result<XAIPrepaidBalanceReading, ProviderError> {
        do {
            return .success(try await XAIPrepaidBalanceFixtureInterpreter.read(
                definition: definition,
                teamID: teamID,
                secret: secret,
                using: http
            ))
        } catch let error as ProviderError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.network("Unexpected cancellation in offline fixture."))
        } catch {
            return .failure(.network("Unexpected failure in offline fixture."))
        }
    }

    private static func redacted(
        _ request: HTTPRequest,
        id: String,
        secret: String
    ) -> XAIPrepaidBalanceFixture.ExpectedRequest {
        XAIPrepaidBalanceFixture.ExpectedRequest(
            id: id,
            method: request.method,
            url: request.url.absoluteString,
            headers: request.headers.mapValues { $0.replacingOccurrences(of: secret, with: "<secret>") }
        )
    }

    private static func matches(
        _ error: ProviderError,
        name: String,
        retryAfterSeconds: Double?
    ) -> Bool {
        switch (name, error) {
        case ("needsAuthentication", .needsAuthentication): true
        case ("network", .network): true
        case ("invalidResponse", .invalidResponse): true
        case ("unavailable", .unavailable): true
        case ("rateLimited", .rateLimited(let actual)):
            if let expected = retryAfterSeconds, let actual {
                abs(actual - expected) < 0.001
            } else {
                actual == nil && retryAfterSeconds == nil
            }
        default: false
        }
    }

    private static func isInvalidResponse(
        _ result: Result<XAIPrepaidBalanceReading, ProviderError>
    ) -> Bool {
        guard case .failure(.invalidResponse) = result else { return false }
        return true
    }

    private static func isAuthenticationFailure(
        _ result: Result<XAIPrepaidBalanceReading, ProviderError>
    ) -> Bool {
        guard case .failure(.needsAuthentication) = result else { return false }
        return true
    }

    private static func isUnavailable(
        _ result: Result<XAIPrepaidBalanceReading, ProviderError>
    ) -> Bool {
        guard case .failure(.unavailable) = result else { return false }
        return true
    }

    private static func isNetwork(_ result: Result<XAIPrepaidBalanceReading, ProviderError>) -> Bool {
        guard case .failure(.network) = result else { return false }
        return true
    }
}
