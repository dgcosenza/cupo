import Foundation
import Testing
import CupoCore
import CupoTestSupport

/// Exercises the test-target-only Hyperbolic evaluator using checked-in fixtures and scripted HTTP.
@Suite struct HyperbolicFixtureInterpreterTests {
    private let fixtureSecret = "hyperbolic-fixture-secret-do-not-log"

    @Test func allSevenFixturesMatchReadingsErrorsAndRedactedRequests() async throws {
        let definition = try Self.loadDefinition()
        let directory = Self.repositoryRoot.appendingPathComponent(
            "providers/conformance/hyperbolic",
            isDirectory: true
        )
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let expectedNames = [
            "auth-failure.json", "invalid.json", "server-error.json", "string-grouped.json",
            "transport-failure.json", "typical.json", "zero-balance.json",
        ]
        #expect(fixtures.map(\.lastPathComponent) == expectedNames)

        var requestExpectationSeen = false
        for url in fixtures {
            let fixture = try HyperbolicFixture.parse(Data(contentsOf: url))
            let http = Self.httpClient(for: fixture.response)
            let outcome = await Self.outcome(definition: definition, secret: fixtureSecret, http: http)

            switch (fixture.expected, outcome) {
            case (.error(let name, let retryAfter), .failure(let error)):
                #expect(Self.matches(error, name: name, retryAfterSeconds: retryAfter))
                #expect(!error.message.contains(fixtureSecret))
            case (.reading(let expectedFacts), .success(let reading)):
                #expect(reading.facts == expectedFacts)
            default:
                #expect(Bool(false), "\(url.lastPathComponent) returned the wrong result kind")
            }

            let requests = http.requests
            #expect(requests.count == 1)
            for request in requests {
                #expect(request.method == "GET")
                #expect(request.url.absoluteString == "https://api.hyperbolic.ai/v2/customer/balance")
                #expect(request.body == nil)
                #expect(request.headers == ["Authorization": "Bearer \(fixtureSecret)"])
                #expect(!request.url.absoluteString.contains(fixtureSecret))
            }
            if let expected = fixture.expectedRequests {
                requestExpectationSeen = true
                #expect(expected.count == requests.count)
                let actual = requests.map {
                    Self.redacted($0, id: definition.request.id, secret: fixtureSecret)
                }
                #expect(actual == expected)
            }
        }
        #expect(requestExpectationSeen)
    }

    @Test func definitionPinsHyperbolicRequestAndCentsScale() throws {
        let definitionURL = Self.repositoryRoot.appendingPathComponent("providers/definitions/hyperbolic.json")
        let original = String(decoding: try Data(contentsOf: definitionURL), as: UTF8.self)
        let parsed = try HyperbolicDefinition.parse(Data(original.utf8))
        #expect(parsed.request.id == "balance")
        #expect(parsed.request.url.absoluteString == "https://api.hyperbolic.ai/v2/customer/balance")
        #expect(parsed.request.headers == ["Authorization": "Bearer {{secret}}"])
        #expect(parsed.fact == HyperbolicDefinition.Fact(label: "Credit balance", path: "balanceCents", scale: 0.01))

        let mutations: [(name: String, json: String)] = [
            ("provider ID", original.replacingOccurrences(of: #""id": "hyperbolic""#, with: #""id": "other""#)),
            ("request method", original.replacingOccurrences(of: #""method": "GET""#, with: #""method": "POST""#)),
            (
                "request URL",
                original.replacingOccurrences(
                    of: "https://api.hyperbolic.ai/v2/customer/balance",
                    with: "https://example.invalid/balance"
                )
            ),
            ("scale", original.replacingOccurrences(of: #""scale": 0.01"#, with: #""scale": 1"#)),
            ("scale type", original.replacingOccurrences(of: #""scale": 0.01"#, with: #""scale": "0.01""#)),
            ("fact path", original.replacingOccurrences(of: #""path": "balanceCents""#, with: #""path": "balance""#)),
            ("currency", original.replacingOccurrences(of: #""currency": "USD""#, with: #""currency": "EUR""#)),
            (
                "authorization template",
                original.replacingOccurrences(of: #""Bearer {{secret}}""#, with: #""Bearer {{secret}}-extra""#)
            ),
            ("unknown field", original.replacingOccurrences(of: #""schema": 1,"#, with: #""schema": 1, "futureKey": true,"#)),
        ]

        for mutation in mutations {
            #expect(mutation.json != original, "\(mutation.name) mutation should apply")
            #expect(throws: ProviderError.self) {
                try HyperbolicDefinition.parse(Data(mutation.json.utf8))
            }
        }
    }

    @Test func centsAreScaledBeforeReusingTheVercelUSDFormatter() async throws {
        let definition = try Self.loadDefinition()
        let cases: [(String, String)] = [
            (#"{"balanceCents":1250}"#, "$12.50"),
            (#"{"balanceCents":"100000"}"#, "$1,000.00"),
            (#"{"balanceCents":0}"#, "$0.00"),
            (#"{"balanceCents":-1234}"#, "-$12.34"),
        ]
        for (body, expected) in cases {
            let outcome = await Self.outcome(definition: definition, body: body)
            guard case .success(let reading) = outcome else {
                #expect(Bool(false), "A finite balanceCents value should produce a USD fact")
                continue
            }
            #expect(reading.facts == [HyperbolicFactReading(label: "Credit balance", value: expected)])
        }
    }

    @Test func fixtureParserRejectsUnknownAndConflictingShapes() throws {
        let fixtureURL = Self.repositoryRoot.appendingPathComponent(
            "providers/conformance/hyperbolic/typical.json"
        )
        let typical = String(decoding: try Data(contentsOf: fixtureURL), as: UTF8.self)
        let mutations = [
            typical.replacingOccurrences(
                of: #""settings": {},"#,
                with: #""settings": {}, "future": true,"#
            ),
            typical.replacingOccurrences(of: #""plan": null"#, with: #""plan": "unexpected""#),
            typical.replacingOccurrences(
                of: #""status": 200"#,
                with: #""status": "200""#
            ),
            typical.replacingOccurrences(
                of: #""body": {"#,
                with: #""bodyText": "also text", "body": {"#
            ),
            typical.replacingOccurrences(
                of: #""method": "GET","#,
                with: #""method": "GET", "body": null,"#
            ),
        ]

        for mutation in mutations {
            #expect(mutation != typical)
            #expect(throws: ProviderError.self) {
                try HyperbolicFixture.parse(Data(mutation.utf8))
            }
        }
    }

    @Test func invalidBalanceAndStatusResponsesKeepDistinctErrors() async throws {
        let definition = try Self.loadDefinition()

        let invalidBalance = await Self.outcome(definition: definition, body: #"{"maxOverdraftCents":0}"#)
        #expect(Self.isInvalidResponse(invalidBalance))

        let notFound = await Self.outcome(definition: definition, status: 404, body: #"{}"#)
        #expect(Self.isUnavailable(notFound))

        let forbidden = await Self.outcome(definition: definition, status: 403, body: #"not-json"#)
        #expect(Self.isAuthenticationFailure(forbidden))

        let serverError = await Self.outcome(definition: definition, status: 500, body: #"not-json"#)
        #expect(Self.isNetwork(serverError))

        let transport = try HyperbolicFixture.parse(
            Data(#"{"description":"Offline transport failure","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"balance":{"transportError":true}},"expect":{"error":"network"}}"#.utf8)
        )
        let transportOutcome = await Self.outcome(
            definition: definition,
            secret: fixtureSecret,
            http: Self.httpClient(for: transport.response)
        )
        #expect(Self.isNetwork(transportOutcome))
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../", isDirectory: true).standardizedFileURL
    }

    private static func loadDefinition() throws -> HyperbolicDefinition {
        try HyperbolicDefinition.parse(
            Data(contentsOf: repositoryRoot.appendingPathComponent("providers/definitions/hyperbolic.json"))
        )
    }

    private static func httpClient(for response: HyperbolicFixture.Response) -> FakeHTTPClient {
        let client = FakeHTTPClient()
        client.on("GET", urlContaining: "https://api.hyperbolic.ai/v2/customer/balance") { _ in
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
        definition: HyperbolicDefinition,
        body: String
    ) async -> Result<HyperbolicReading, ProviderError> {
        await outcome(
            definition: definition,
            status: 200,
            body: body
        )
    }

    private static func outcome(
        definition: HyperbolicDefinition,
        status: Int,
        body: String
    ) async -> Result<HyperbolicReading, ProviderError> {
        let response = HyperbolicFixture.Response(
            status: status,
            headers: [:],
            body: Data(body.utf8),
            transportError: false
        )
        return await outcome(
            definition: definition,
            secret: fixtureSecret,
            http: httpClient(for: response)
        )
    }

    private static func outcome(
        definition: HyperbolicDefinition,
        secret: String,
        http: FakeHTTPClient
    ) async -> Result<HyperbolicReading, ProviderError> {
        do {
            return .success(try await HyperbolicFixtureInterpreter.read(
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

    private static var fixtureSecret: String { "hyperbolic-fixture-secret-do-not-log" }

    private static func redacted(
        _ request: HTTPRequest,
        id: String,
        secret: String
    ) -> HyperbolicFixture.ExpectedRequest {
        HyperbolicFixture.ExpectedRequest(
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

    private static func isInvalidResponse(_ result: Result<HyperbolicReading, ProviderError>) -> Bool {
        guard case .failure(.invalidResponse) = result else { return false }
        return true
    }

    private static func isAuthenticationFailure(_ result: Result<HyperbolicReading, ProviderError>) -> Bool {
        guard case .failure(.needsAuthentication) = result else { return false }
        return true
    }

    private static func isUnavailable(_ result: Result<HyperbolicReading, ProviderError>) -> Bool {
        guard case .failure(.unavailable) = result else { return false }
        return true
    }

    private static func isNetwork(_ result: Result<HyperbolicReading, ProviderError>) -> Bool {
        guard case .failure(.network) = result else { return false }
        return true
    }
}
