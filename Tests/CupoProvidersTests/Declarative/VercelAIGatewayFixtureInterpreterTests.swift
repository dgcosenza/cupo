import Foundation
import Testing
import CupoCore
import CupoTestSupport

/// Exercises the test-target-only Vercel AI Gateway evaluator against offline fixtures.
@Suite struct VercelAIGatewayFixtureInterpreterTests {
    private let fixtureSecret = "vercel-fixture-secret-do-not-log"

    @Test func allSevenFixturesMatchReadingsErrorsAndRedactedRequests() async throws {
        let definition = try Self.loadDefinition()
        let directory = Self.repositoryRoot.appendingPathComponent(
            "providers/conformance/vercel-ai-gateway",
            isDirectory: true
        )
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let expectedNames = [
            "auth-failure.json", "invalid.json", "oddest.json", "rate-limited.json",
            "server-error.json", "typical.json", "zero-balance.json",
        ]
        #expect(fixtures.map(\.lastPathComponent) == expectedNames)

        var requestExpectationSeen = false
        for url in fixtures {
            let fixture = try VercelAIGatewayFixture.parse(Data(contentsOf: url))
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
                #expect(request.url.absoluteString == "https://ai-gateway.vercel.sh/v1/credits")
                #expect(request.body == nil)
                #expect(request.headers["Authorization"] == "Bearer \(fixtureSecret)")
                #expect(!request.url.absoluteString.contains(fixtureSecret))
            }
            if let expected = fixture.expectedRequests {
                requestExpectationSeen = true
                #expect(expected.allSatisfy { $0.id == definition.request.id })
                let redactedRequests = requests.map {
                    Self.redacted($0, id: definition.request.id, secret: fixtureSecret)
                }
                #expect(redactedRequests == expected)
            }
        }
        #expect(requestExpectationSeen)
    }

    @Test func currencyFormattingAcceptsNumbersAndNumericStrings() {
        #expect(VercelAIGatewayInterpreter.renderUSD(.number(0)) == "$0.00")
        #expect(VercelAIGatewayInterpreter.renderUSD(.string("95.50")) == "$95.50")
        #expect(VercelAIGatewayInterpreter.renderUSD(.number(1_234_567.89)) == "$1,234,567.89")
        #expect(VercelAIGatewayInterpreter.renderUSD(.number(-12.34)) == "-$12.34")
        #expect(VercelAIGatewayInterpreter.renderUSD(.string("-1234.5")) == "-$1,234.50")
        #expect(VercelAIGatewayInterpreter.renderUSD(.number(-0.0)) == "$0.00")
        #expect(VercelAIGatewayInterpreter.renderUSD(.string("1e3")) == "$1,000.00")
        #expect(VercelAIGatewayInterpreter.renderUSD(.string("not a number")) == nil)
        #expect(VercelAIGatewayInterpreter.renderUSD(.bool(true)) == nil)
        #expect(VercelAIGatewayInterpreter.renderUSD(.null) == nil)
        #expect(VercelAIGatewayInterpreter.renderUSD(.number(.infinity)) == nil)
    }

    @Test func retryAfterFixtureAcceptsOneWeekAndRejectsAnythingLonger() throws {
        let fixtureURL = Self.repositoryRoot.appendingPathComponent(
            "providers/conformance/vercel-ai-gateway/rate-limited.json"
        )
        let original = String(decoding: try Data(contentsOf: fixtureURL), as: UTF8.self)
        let atLimit = original.replacingOccurrences(
            of: #""retryAfterSeconds": 60"#,
            with: #""retryAfterSeconds": 604800"#
        )
        #expect(atLimit != original)
        let parsed = try Self.parseFixture(atLimit)
        if case .error(let name, let retryAfterSeconds) = parsed.expected {
            #expect(name == "rateLimited")
            #expect(retryAfterSeconds == HTTPResponse.maximumRetryAfter)
        } else {
            #expect(Bool(false), "the boundary fixture should remain a rate limit error")
        }

        let aboveLimit = original.replacingOccurrences(
            of: #""retryAfterSeconds": 60"#,
            with: #""retryAfterSeconds": 604801"#
        )
        #expect(aboveLimit != original)
        #expect(throws: ProviderError.self) {
            try Self.parseFixture(aboveLimit)
        }
    }

    @Test func partialFieldsKeepUsableCreditsAndAllMissingFieldsFail() async throws {
        let definition = try Self.loadDefinition()
        let validCases: [(String, [VercelAIGatewayFactReading])] = [
            (
                #"{"balance":"20.00"}"#,
                [VercelAIGatewayFactReading(label: "Credits left", value: "$20.00")]
            ),
            (
                #"{"balance":null,"total_used":"7.50"}"#,
                [VercelAIGatewayFactReading(label: "Credits used to date", value: "$7.50")]
            ),
            (
                #"{"balance":true,"total_used":0}"#,
                [VercelAIGatewayFactReading(label: "Credits used to date", value: "$0.00")]
            ),
        ]
        for (body, expectedFacts) in validCases {
            let outcome = await Self.outcome(definition: definition, body: body)
            guard case .success(let reading) = outcome else {
                #expect(Bool(false), "A partially valid credits response should retain supported facts")
                continue
            }
            #expect(reading.facts == expectedFacts)
        }

        let noFacts = await Self.outcome(
            definition: definition,
            body: #"{"balance":"bad","total_used":null}"#
        )
        #expect(Self.isInvalidResponse(noFacts))
    }

    @Test func statusPrecedesBodyParsingAndTransportFailureMapsToNetwork() async throws {
        let definition = try Self.loadDefinition()
        let authentication = await Self.outcome(
            definition: definition,
            response: VercelAIGatewayFixture.Response(status: 403, headers: [:], body: Data("not-json".utf8))
        )
        #expect(Self.matches(authentication, name: "needsAuthentication", retryAfterSeconds: nil))

        let unavailable = await Self.outcome(
            definition: definition,
            response: VercelAIGatewayFixture.Response(status: 404, headers: [:], body: Data("not-json".utf8))
        )
        #expect(Self.matches(unavailable, name: "unavailable", retryAfterSeconds: nil))

        let rateLimited = await Self.outcome(
            definition: definition,
            response: VercelAIGatewayFixture.Response(status: 429, headers: [:], body: Data("Too many requests".utf8))
        )
        #expect(Self.matches(rateLimited, name: "rateLimited", retryAfterSeconds: nil))

        let serviceError = await Self.outcome(
            definition: definition,
            response: VercelAIGatewayFixture.Response(status: 503, headers: [:], body: Data())
        )
        #expect(Self.matches(serviceError, name: "network", retryAfterSeconds: nil))

        let transportFixture = try Self.parseFixture(
            #"{"description":"Synthetic transport failure.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"credits":{"transportError":true}},"expect":{"error":"network"}}"#
        )
        let transport = await Self.outcome(
            definition: definition,
            secret: fixtureSecret,
            http: Self.httpClient(for: transportFixture.response)
        )
        guard case .failure(let transportError) = transport else {
            #expect(Bool(false), "A fixture transport failure should map to network")
            return
        }
        #expect(Self.matches(transportError, name: "network", retryAfterSeconds: nil))

        let invalidBody = await Self.outcome(definition: definition, body: "not-json")
        #expect(Self.isInvalidResponse(invalidBody))
    }

    @Test func emptySecretNeverSendsARequest() async throws {
        let definition = try Self.loadDefinition()
        let http = Self.httpClient(
            for: VercelAIGatewayFixture.Response(
                status: 200,
                headers: [:],
                body: Data(#"{"balance":"95.50"}"#.utf8)
            )
        )
        let outcome = await Self.outcome(definition: definition, secret: "", http: http)
        #expect(Self.isAuthenticationFailure(outcome))
        #expect(http.requests.isEmpty)
    }

    @Test func unsupportedDefinitionAndFixtureMutationsAreRejected() throws {
        let definitionURL = Self.repositoryRoot.appendingPathComponent("providers/definitions/vercel-ai-gateway.json")
        let originalDefinition = String(decoding: try Data(contentsOf: definitionURL), as: UTF8.self)
        let definitionMutations: [(name: String, value: String)] = [
            ("provider ID", originalDefinition.replacingOccurrences(of: #""id": "vercel-ai-gateway""#, with: #""id": "other""#)),
            ("schema type", originalDefinition.replacingOccurrences(of: #""schema": 1"#, with: #""schema": "1""#)),
            ("display name", originalDefinition.replacingOccurrences(of: #""displayName": "Vercel AI Gateway""#, with: #""displayName": "Other""#)),
            ("tint", originalDefinition.replacingOccurrences(of: ##""tintHex": "#111111""##, with: ##""tintHex": "#000000""##)),
            ("request method", originalDefinition.replacingOccurrences(of: #""method": "GET""#, with: #""method": "POST""#)),
            ("currency", originalDefinition.replacingOccurrences(of: #""currency": "USD""#, with: #""currency": "EUR""#)),
            ("fact style", originalDefinition.replacingOccurrences(of: #""style": "currency""#, with: #""style": "number""#)),
            ("unknown key", originalDefinition.replacingOccurrences(of: #""schema": 1,"#, with: #""schema": 1, "futureKey": true,"#)),
        ]
        for mutation in definitionMutations {
            #expect(mutation.value != originalDefinition, "\(mutation.name) mutation did not apply")
            do {
                _ = try VercelAIGatewayDefinition.parse(Data(mutation.value.utf8))
                #expect(Bool(false), "\(mutation.name) mutation was accepted")
            } catch let error as ProviderError {
                #expect(error.message == "The Vercel AI Gateway fixture definition is invalid or uses unsupported syntax.")
            } catch {
                #expect(Bool(false), "\(mutation.name) returned a non-provider error")
            }
        }

        let fixtureURL = Self.repositoryRoot.appendingPathComponent(
            "providers/conformance/vercel-ai-gateway/typical.json"
        )
        let originalFixture = String(decoding: try Data(contentsOf: fixtureURL), as: UTF8.self)
        let fixtureMutations = [
            originalFixture.replacingOccurrences(of: #""status": 200"#, with: #""status": "200""#),
            originalFixture.replacingOccurrences(of: #""settings": {}"#, with: #""settings": {}, "future": true"#),
            originalFixture.replacingOccurrences(of: #""now": "2026-10-12T15:00:00Z""#, with: #""now": "not a timestamp""#),
        ]
        for mutation in fixtureMutations {
            #expect(mutation != originalFixture)
            #expect(throws: ProviderError.self) {
                try VercelAIGatewayFixture.parse(Data(mutation.utf8))
            }
        }
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../", isDirectory: true).standardizedFileURL
    }

    private static func loadDefinition() throws -> VercelAIGatewayDefinition {
        try VercelAIGatewayDefinition.parse(
            Data(contentsOf: repositoryRoot.appendingPathComponent("providers/definitions/vercel-ai-gateway.json"))
        )
    }

    private static func parseFixture(_ rawJSON: String) throws -> VercelAIGatewayFixture {
        try VercelAIGatewayFixture.parse(Data(rawJSON.utf8))
    }

    private static func httpClient(for response: VercelAIGatewayFixture.Response) -> FakeHTTPClient {
        let client = FakeHTTPClient()
        client.on("GET", urlContaining: "https://ai-gateway.vercel.sh/v1/credits") { _ in
            if response.transportError {
                throw ProviderError.network("Synthetic offline fixture transport error.")
            }
            return HTTPResponse(status: response.status, headers: response.headers, body: response.body)
        }
        return client
    }

    private static func outcome(
        definition: VercelAIGatewayDefinition,
        body: String
    ) async -> Result<VercelAIGatewayReading, ProviderError> {
        let response = VercelAIGatewayFixture.Response(status: 200, headers: [:], body: Data(body.utf8))
        return await outcome(definition: definition, secret: fixtureSecret, http: httpClient(for: response))
    }

    private static func outcome(
        definition: VercelAIGatewayDefinition,
        response: VercelAIGatewayFixture.Response
    ) async -> Result<VercelAIGatewayReading, ProviderError> {
        await outcome(definition: definition, secret: fixtureSecret, http: httpClient(for: response))
    }

    private static func outcome(
        definition: VercelAIGatewayDefinition,
        secret: String,
        http: FakeHTTPClient
    ) async -> Result<VercelAIGatewayReading, ProviderError> {
        do {
            return .success(try await VercelAIGatewayInterpreter.read(definition: definition, secret: secret, using: http))
        } catch let error as ProviderError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.network("Unexpected cancellation in offline fixture."))
        } catch {
            return .failure(.network("Unexpected failure in offline fixture."))
        }
    }

    private static var fixtureSecret: String { "vercel-fixture-secret-do-not-log" }

    private static func redacted(
        _ request: HTTPRequest,
        id: String,
        secret: String
    ) -> VercelAIGatewayFixture.ExpectedRequest {
        VercelAIGatewayFixture.ExpectedRequest(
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

    private static func matches(
        _ result: Result<VercelAIGatewayReading, ProviderError>,
        name: String,
        retryAfterSeconds: Double?
    ) -> Bool {
        guard case .failure(let error) = result else { return false }
        return matches(error, name: name, retryAfterSeconds: retryAfterSeconds)
    }

    private static func isInvalidResponse(_ result: Result<VercelAIGatewayReading, ProviderError>) -> Bool {
        guard case .failure(.invalidResponse) = result else { return false }
        return true
    }

    private static func isAuthenticationFailure(_ result: Result<VercelAIGatewayReading, ProviderError>) -> Bool {
        guard case .failure(.needsAuthentication) = result else { return false }
        return true
    }
}
