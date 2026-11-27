import Foundation
import Testing
import CupoCore
import CupoTestSupport

/// Exercises the checked-in Novita definition and conformance corpus offline with a fake HTTP client.
@Suite struct NovitaFixtureInterpreterTests {
    private static let fixtureSecret = "novita-fixture-secret-do-not-log"

    @Test func allSevenFixturesMatchReadingsErrorsAndRedactedRequests() async throws {
        let definition = try Self.loadDefinition()
        let directory = Self.repositoryRoot.appendingPathComponent("providers/conformance/novita", isDirectory: true)
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let expectedNames = [
            "auth-failure.json", "invalid.json", "numbers-and-zero.json", "rate-limited.json",
            "server-error.json", "transport-failure.json", "typical.json",
        ]
        #expect(fixtures.map(\.lastPathComponent) == expectedNames)

        var redactedExpectationSeen = false
        for url in fixtures {
            let fixture = try NovitaFixture.parse(Data(contentsOf: url))
            let http = Self.httpClient(for: fixture.response)
            let outcome = await Self.outcome(definition: definition, secret: Self.fixtureSecret, http: http)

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
                let components = URLComponents(url: request.url, resolvingAgainstBaseURL: false)
                #expect(request.method == "GET")
                #expect(request.url.absoluteString == "https://api.novita.ai/openapi/v1/billing/balance/detail")
                #expect(components?.scheme == "https")
                #expect(components?.host == "api.novita.ai")
                #expect(components?.user == nil)
                #expect(components?.password == nil)
                #expect(components?.query == nil)
                #expect(components?.fragment == nil)
                #expect(request.body == nil)
                #expect(request.headers == [
                    "Authorization": "Bearer \(Self.fixtureSecret)",
                    "Content-Type": "application/json",
                ])
                #expect(!request.url.absoluteString.contains(Self.fixtureSecret))
            }
            if let expected = fixture.expectedRequests {
                redactedExpectationSeen = true
                #expect(expected.count == requests.count)
                let actual = requests.map {
                    Self.redacted($0, id: definition.request.id, secret: Self.fixtureSecret)
                }
                #expect(actual == expected)
            }
        }
        #expect(redactedExpectationSeen)
    }

    @Test func definitionPinsMetadataCredentialsRequestAndOrderedFactShape() throws {
        let definitionURL = Self.repositoryRoot.appendingPathComponent("providers/definitions/novita.json")
        let original = String(decoding: try Data(contentsOf: definitionURL), as: UTF8.self)
        let definition = try NovitaDefinition.parse(Data(original.utf8))
        #expect(definition.request.id == "balance")
        #expect(definition.request.url.absoluteString == "https://api.novita.ai/openapi/v1/billing/balance/detail")
        #expect(definition.request.headers == [
            "Authorization": "Bearer {{secret}}",
            "Content-Type": "application/json",
        ])
        #expect(definition.facts == [
            NovitaDefinition.Fact(label: "Credit balance", path: "availableBalance", scale: 0.0001),
            NovitaDefinition.Fact(label: "Top-up balance", path: "cashBalance", scale: 0.0001),
            NovitaDefinition.Fact(label: "Credit limit", path: "creditLimit", scale: 0.0001),
            NovitaDefinition.Fact(label: "Amount owed", path: "outstandingInvoices", scale: 0.0001),
        ])

        let mutations: [(name: String, json: String)] = [
            ("schema", original.replacingOccurrences(of: #""schema": 1"#, with: #""schema": 2"#)),
            ("provider ID", original.replacingOccurrences(of: #""id": "novita""#, with: #""id": "other""#)),
            (
                "display name",
                original.replacingOccurrences(of: #""displayName": "Novita AI balance""#, with: #""displayName": "Other""#)
            ),
            ("vendor", original.replacingOccurrences(of: #""vendor": "Novita AI""#, with: #""vendor": "Other""#)),
            (
                "summary",
                original.replacingOccurrences(of: "Credit balance, top-up balance", with: "Other balance")
            ),
            (
                "status",
                original.replacingOccurrences(of: #""status": "experimental""#, with: #""status": "verified""#)
            ),
            (
                "documentation",
                original.replacingOccurrences(
                    of: "https://docs.novita.ai/api-reference/basic-get-user-balance.md",
                    with: "https://example.invalid/docs"
                )
            ),
            (
                "fallback symbol",
                original.replacingOccurrences(of: #""fallbackSymbol": "creditcard""#, with: #""fallbackSymbol": "bolt""#)
            ),
            ("tint", original.replacingOccurrences(of: ##""tintHex": "#4F46E5""##, with: ##""tintHex": "#222222""##)),
            ("secret env", original.replacingOccurrences(of: "NOVITA_API_KEY", with: "OTHER_API_KEY")),
            ("secret template", original.replacingOccurrences(of: #""Bearer {{secret}}""#, with: #""Bearer other""#)),
            ("request ID", original.replacingOccurrences(of: #""id": "balance""#, with: #""id": "other""#)),
            ("request method", original.replacingOccurrences(of: #""method": "GET""#, with: #""method": "POST""#)),
            ("endpoint", original.replacingOccurrences(of: "/billing/balance/detail", with: "/billing/other")),
            (
                "content type",
                original.replacingOccurrences(of: "application/json", with: "text/plain")
            ),
            ("fact order and path", original.replacingOccurrences(of: #""path": "availableBalance""#, with: #""path": "cashBalance""#)),
            ("scale", original.replacingOccurrences(of: #""scale": 0.0001"#, with: #""scale": 1"#)),
            (
                "scale type",
                original.replacingOccurrences(of: #""scale": 0.0001"#, with: #""scale": "0.0001""#)
            ),
            (
                "currency",
                original.replacingOccurrences(of: #""currency": "USD""#, with: #""currency": "EUR""#)
            ),
            (
                "pending charges substitution",
                original.replacingOccurrences(of: #""path": "outstandingInvoices""#, with: #""path": "pendingCharges""#)
            ),
            (
                "unknown top-level field",
                original.replacingOccurrences(of: #""schema": 1,"#, with: #""schema": 1, "future": true,"#)
            ),
        ]
        for mutation in mutations {
            #expect(mutation.json != original, "\(mutation.name) mutation should apply")
            #expect(throws: ProviderError.self) {
                try NovitaDefinition.parse(Data(mutation.json.utf8))
            }
        }
    }

    @Test func partialAndMalformedAmountsKeepOnlyValidOrderedFields() async throws {
        let definition = try Self.loadDefinition()
        let cases: [(body: String, expected: [NovitaFactReading])] = [
            (
                #"{"availableBalance":"10000","outstandingInvoices":2500,"pendingCharges":999999}"#,
                [
                    NovitaFactReading(label: "Credit balance", value: "$1.00"),
                    NovitaFactReading(label: "Amount owed", value: "$0.25"),
                ]
            ),
            (
                #"{"availableBalance":true,"cashBalance":null,"creditLimit":"12x","outstandingInvoices":"-5000"}"#,
                [NovitaFactReading(label: "Amount owed", value: "-$0.50")]
            ),
            (
                #"{"availableBalance":123456,"cashBalance":"0","creditLimit":25000,"outstandingInvoices":500}"#,
                [
                    NovitaFactReading(label: "Credit balance", value: "$12.35"),
                    NovitaFactReading(label: "Top-up balance", value: "$0.00"),
                    NovitaFactReading(label: "Credit limit", value: "$2.50"),
                    NovitaFactReading(label: "Amount owed", value: "$0.05"),
                ]
            ),
        ]
        for item in cases {
            let result = await Self.outcome(definition: definition, body: item.body)
            guard case .success(let reading) = result else {
                #expect(Bool(false), "Valid balance fields should remain available in definition order")
                continue
            }
            #expect(reading.facts == item.expected)
            #expect(!reading.facts.contains { $0.label == "pendingCharges" })
        }

        for body in [
            #"{"availableBalance":true,"cashBalance":null,"creditLimit":"bad","outstandingInvoices":[]}"#,
            #"{"pendingCharges":123456}"#,
        ] {
            let result = await Self.outcome(definition: definition, body: body)
            #expect(Self.isInvalidResponse(result))
        }
    }

    @Test func malformedJSONAndUnexpectedStatusesMapToDistinctErrors() async throws {
        let definition = try Self.loadDefinition()
        let malformed = await Self.outcome(definition: definition, body: "not-json")
        #expect(Self.isInvalidResponse(malformed))

        let notFound = await Self.outcome(definition: definition, status: 404, body: "not-json")
        #expect(Self.isUnavailable(notFound))

        let serverError = await Self.outcome(definition: definition, status: 500, body: "not-json")
        #expect(Self.isNetwork(serverError))
    }

    @Test func emptySecretNeverSendsRequest() async throws {
        let definition = try Self.loadDefinition()
        let http = Self.httpClient(
            for: NovitaFixture.Response(
                status: 200,
                headers: [:],
                body: Data(#"{"availableBalance":10000}"#.utf8),
                transportError: false
            )
        )
        let result = await Self.outcome(definition: definition, secret: "", http: http)
        #expect(Self.isAuthenticationFailure(result))
        #expect(http.requests.isEmpty)
    }

    @Test func fixtureParserRejectsUnexpectedShapeAndInvalidStatuses() throws {
        let fixtureURL = Self.repositoryRoot.appendingPathComponent("providers/conformance/novita/typical.json")
        let typical = String(decoding: try Data(contentsOf: fixtureURL), as: UTF8.self)
        let mutations = [
            typical.replacingOccurrences(of: #""status": 200"#, with: #""status": "200""#),
            typical.replacingOccurrences(of: #""status": 200"#, with: #""status": 99"#),
            typical.replacingOccurrences(of: #""status": 200"#, with: #""status": 600"#),
            typical.replacingOccurrences(of: #""settings": {}"#, with: #""settings": {"extra": true}"#),
            typical.replacingOccurrences(of: #""now": "2026-10-12T15:00:00Z""#, with: #""now": "not a timestamp""#),
            typical.replacingOccurrences(of: #""body": {"#, with: #""bodyText": "ignored", "body": {"#),
            typical.replacingOccurrences(of: #""balance": {"#, with: #""balance": {}, "other": {"#),
        ]
        for mutation in mutations {
            #expect(mutation != typical)
            #expect(throws: ProviderError.self) {
                try NovitaFixture.parse(Data(mutation.utf8))
            }
        }
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../", isDirectory: true).standardizedFileURL
    }

    private static func loadDefinition() throws -> NovitaDefinition {
        try NovitaDefinition.parse(
            Data(contentsOf: repositoryRoot.appendingPathComponent("providers/definitions/novita.json"))
        )
    }

    private static func httpClient(for response: NovitaFixture.Response) -> FakeHTTPClient {
        let client = FakeHTTPClient()
        client.on("GET", urlContaining: "https://api.novita.ai/openapi/v1/billing/balance/detail") { _ in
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
        definition: NovitaDefinition,
        body: String
    ) async -> Result<NovitaReading, ProviderError> {
        await outcome(definition: definition, status: 200, body: body)
    }

    private static func outcome(
        definition: NovitaDefinition,
        status: Int,
        body: String
    ) async -> Result<NovitaReading, ProviderError> {
        let response = NovitaFixture.Response(
            status: status,
            headers: [:],
            body: Data(body.utf8),
            transportError: false
        )
        return await outcome(
            definition: definition,
            secret: Self.fixtureSecret,
            http: httpClient(for: response)
        )
    }

    private static func outcome(
        definition: NovitaDefinition,
        secret: String,
        http: FakeHTTPClient
    ) async -> Result<NovitaReading, ProviderError> {
        do {
            return .success(try await NovitaFixtureInterpreter.read(
                definition: definition,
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
    ) -> NovitaFixture.ExpectedRequest {
        NovitaFixture.ExpectedRequest(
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
        _ result: Result<NovitaReading, ProviderError>
    ) -> Bool {
        guard case .failure(.invalidResponse) = result else { return false }
        return true
    }

    private static func isAuthenticationFailure(
        _ result: Result<NovitaReading, ProviderError>
    ) -> Bool {
        guard case .failure(.needsAuthentication) = result else { return false }
        return true
    }

    private static func isUnavailable(_ result: Result<NovitaReading, ProviderError>) -> Bool {
        guard case .failure(.unavailable) = result else { return false }
        return true
    }

    private static func isNetwork(_ result: Result<NovitaReading, ProviderError>) -> Bool {
        guard case .failure(.network) = result else { return false }
        return true
    }
}
