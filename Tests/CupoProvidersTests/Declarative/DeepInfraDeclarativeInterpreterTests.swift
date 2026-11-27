import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Runs the offline DeepInfra slice against its checked-in definition and conformance corpus.
@Suite struct DeepInfraDeclarativeInterpreterTests {
    private let fixtureSecret = "deepinfra-fixture-secret-do-not-log"

    @Test func allEightFixturesMatchReadingsErrorsAndRedactedRequests() async throws {
        let root = Self.repositoryRoot
        let definition = try DeepInfraDefinition.parse(
            Data(contentsOf: root.appendingPathComponent("providers/definitions/deepinfra.json"))
        )
        let directory = root.appendingPathComponent("providers/conformance/deepinfra", isDirectory: true)
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let expectedNames = [
            "auth-failure.json", "invalid.json", "numeric-strings.json", "rate-limited.json",
            "server-error.json", "transport-failure.json", "typical.json", "validation-error.json",
        ]
        #expect(fixtures.map(\.lastPathComponent) == expectedNames)

        var requestExpectationSeen = false
        for url in fixtures {
            let fixture = try DeepInfraFixture.parse(Data(contentsOf: url), requestID: definition.request.id)
            let http = Self.httpClient(for: fixture.response)
            let outcome = await Self.outcome(definition: definition, secret: fixtureSecret, http: http)

            switch (fixture.expected, outcome) {
            case (.error(let name, let retryAfter), .failure(let error)):
                #expect(Self.matches(error, name: name, retryAfter: retryAfter))
                #expect(!error.message.contains(fixtureSecret))
            case (.reading(let expectedFacts), .success(let reading)):
                #expect(reading.facts == expectedFacts)
            default:
                #expect(Bool(false), "\(url.lastPathComponent) returned the wrong result kind")
            }

            let requests = http.requests
            #expect(requests.count == 1)
            if let expected = fixture.expectedRequests {
                requestExpectationSeen = true
                #expect(expected.count == requests.count)
                let actual = requests.map { Self.redacted($0, id: definition.request.id, secret: fixtureSecret) }
                #expect(actual == expected)
            }
            for request in requests {
                #expect(request.method == "GET")
                #expect(request.url.absoluteString == "https://api.deepinfra.com/payment/checklist")
                #expect(request.body == nil)
                #expect(request.headers["Authorization"] == "Bearer \(fixtureSecret)")
                #expect(!request.url.absoluteString.contains(fixtureSecret))
            }
        }
        #expect(requestExpectationSeen)
    }

    @Test func decimalSourcesAcceptNumbersAndNumericStringsThenApplyNegate() {
        #expect(DeepInfraInterpreter.sourceNumber(.number(-12.5), negate: true) == 12.5)
        #expect(DeepInfraInterpreter.sourceNumber(.string("-1250"), negate: true) == 1250)
        #expect(DeepInfraInterpreter.sourceNumber(.string("0"), negate: true) == 0)
        #expect(DeepInfraInterpreter.sourceNumber(.string("4.75")) == 4.75)
        #expect(DeepInfraInterpreter.sourceNumber(.string("1e2")) == 100)
        #expect(DeepInfraInterpreter.sourceNumber(.string(" 12")) == nil)
        #expect(DeepInfraInterpreter.sourceNumber(.string("12 ")) == nil)
        #expect(DeepInfraInterpreter.sourceNumber(.string("NaN")) == nil)
        #expect(DeepInfraInterpreter.sourceNumber(.string("1,250")) == nil)
        #expect(DeepInfraInterpreter.sourceNumber(.bool(true)) == nil)
        #expect(DeepInfraInterpreter.sourceNumber(.null) == nil)
    }

    @Test func numberStyleUsesPOSIXGroupingTwoDecimalsAndTrimsZeroes() {
        #expect(DeepInfraInterpreter.renderNumber(0) == "0")
        #expect(DeepInfraInterpreter.renderNumber(1250) == "1,250")
        #expect(DeepInfraInterpreter.renderNumber(1250.5) == "1,250.5")
        #expect(DeepInfraInterpreter.renderNumber(4.75) == "4.75")
        #expect(DeepInfraInterpreter.renderNumber(1234.567) == "1,234.57")
        #expect(DeepInfraInterpreter.renderNumber(-1250.5) == "-1,250.5")
        #expect(DeepInfraInterpreter.renderNumber(1.125) == "1.12")
        #expect(DeepInfraInterpreter.renderNumber(1.375) == "1.38")
        #expect(DeepInfraInterpreter.renderNumber(2.675) == "2.68")
        #expect(DeepInfraInterpreter.renderNumber(2.685) == "2.68")
        #expect(DeepInfraInterpreter.renderNumber(1.015) == "1.02")
        #expect(DeepInfraInterpreter.renderNumber(1.025) == "1.02")
        #expect(DeepInfraInterpreter.renderNumber(0.005) == "0")
        #expect(DeepInfraInterpreter.renderNumber(0.015) == "0.02")
        #expect(DeepInfraInterpreter.renderNumber(-2.675) == "-2.68")
        #expect(DeepInfraInterpreter.renderNumber(-0.005) == "-0")
        #expect(DeepInfraInterpreter.renderNumber(-0.0) == "-0")
        #expect(DeepInfraInterpreter.renderNumber(1_000_000) == "1,000,000")
        #expect(DeepInfraInterpreter.renderNumber(.infinity) == nil)
    }

    @Test func missingWrongTypeAndNonJSONValuesAreOmittedOrInvalidWhenEmpty() async throws {
        let definition = try Self.loadDefinition()

        let oneFactOnly = await Self.outcome(
            definition: definition,
            body: #"{"stripe_balance": -4.5, "recent": "not-a-number"}"#
        )
        #expect(oneFactOnly == .success(DeepInfraReading(facts: [
            DeepInfraFactReading(label: "Ready to spend (no unit given)", value: "4.5"),
        ])))

        let nullValues = await Self.outcome(
            definition: definition,
            body: #"{"stripe_balance": null, "recent": null}"#
        )
        #expect(Self.isInvalidResponse(nullValues))

        let wrongTypes = await Self.outcome(
            definition: definition,
            body: #"{"stripe_balance": "NaN", "recent": false}"#
        )
        #expect(Self.isInvalidResponse(wrongTypes))

        let nonJSON = await Self.outcome(definition: definition, body: "<html>maintenance</html>")
        #expect(Self.isInvalidResponse(nonJSON))
    }

    @Test func statusMappingAndRetryAfterParsingStayDistinct() async throws {
        let definition = try Self.loadDefinition()

        let notFound = await Self.outcome(definition: definition, status: 404, body: #"{}"#)
        #expect(Self.isUnavailable(notFound))

        let forbidden = await Self.outcome(definition: definition, status: 403, body: #"{}"#)
        #expect(Self.isAuthenticationFailure(forbidden))

        let validRetry = await Self.outcome(
            definition: definition,
            status: 429,
            headers: ["Retry-After": "120"],
            body: #"{}"#
        )
        #expect(Self.isRateLimited(validRetry, retryAfter: 120))

        let invalidRetry = await Self.outcome(
            definition: definition,
            status: 429,
            headers: ["Retry-After": "soon"],
            body: #"{}"#
        )
        #expect(Self.isRateLimited(invalidRetry, retryAfter: nil))

        let serverFailure = await Self.outcome(definition: definition, status: 503, body: #"{}"#)
        #expect(Self.isNetwork(serverFailure))
    }

    @Test func definitionRejectsUnsupportedRequestAndSourceMutations() throws {
        let originalURL = Self.repositoryRoot.appendingPathComponent("providers/definitions/deepinfra.json")
        let original = String(decoding: try Data(contentsOf: originalURL), as: UTF8.self)
        let mutations: [(name: String, json: String)] = [
            ("provider ID", original.replacingOccurrences(of: #""id": "deepinfra""#, with: #""id": "other""#)),
            ("fallback symbol", original.replacingOccurrences(of: #""fallbackSymbol": "creditcard""#, with: #""fallbackSymbol": "not-an-sf-symbol""#)),
            ("request URL", original.replacingOccurrences(of: "https://api.deepinfra.com/payment/checklist", with: "http://api.deepinfra.com/payment/checklist")),
            ("request method", original.replacingOccurrences(of: #""method": "GET""#, with: #""method": "POST""#)),
            ("authorization template", original.replacingOccurrences(of: #""Bearer {{secret}}""#, with: #""Bearer {{secret}}-extra""#)),
            ("negate type", original.replacingOccurrences(of: #""path": "stripe_balance", "negate": true"#, with: #""path": "stripe_balance", "negate": "true""#)),
            ("unsupported scale", original.replacingOccurrences(of: #""path": "stripe_balance", "negate": true"#, with: #""path": "stripe_balance", "negate": true, "scale": 1"#)),
            ("fact style", original.replacingOccurrences(of: #""style": "number""#, with: #""style": "currency""#)),
            ("schema type", original.replacingOccurrences(of: #""schema": 1"#, with: #""schema": "1""#)),
            ("unknown key", original.replacingOccurrences(of: #""schema": 1,"#, with: #""schema": 1, "futureKey": true,"#)),
            ("windows", original.replacingOccurrences(of: #""windows": []"#, with: #""windows": [{"id":"unsupported"}]"#)),
        ]

        let accepted = mutations.compactMap { mutation -> String? in
            guard mutation.json != original else { return "\(mutation.name) mutation did not apply" }
            do {
                _ = try DeepInfraDefinition.parse(Data(mutation.json.utf8))
                return mutation.name
            } catch {
                return nil
            }
        }
        #expect(accepted.isEmpty)
    }

    @Test func fixtureParserRejectsUnknownAndConflictingFields() throws {
        let root = Self.repositoryRoot.appendingPathComponent("providers/conformance/deepinfra", isDirectory: true)
        let typical = String(decoding: try Data(contentsOf: root.appendingPathComponent("typical.json")), as: UTF8.self)
        let rateLimited = String(decoding: try Data(contentsOf: root.appendingPathComponent("rate-limited.json")), as: UTF8.self)
        let authFailure = String(decoding: try Data(contentsOf: root.appendingPathComponent("auth-failure.json")), as: UTF8.self)
        let mutations = [
            typical.replacingOccurrences(of: #""settings": {},"#, with: #""settings": {}, "future": true,"#),
            typical.replacingOccurrences(of: #""status": 200"#, with: #""status": "200""#),
            rateLimited.replacingOccurrences(
                of: #""bodyText": "Too Many Requests""#,
                with: #""bodyText": "Too Many Requests", "body": {}"#
            ),
            rateLimited.replacingOccurrences(
                of: #""retryAfterSeconds": 120"#,
                with: #""retryAfterSeconds": "120""#
            ),
            authFailure.replacingOccurrences(
                of: #""expect": { "error": "needsAuthentication" }"#,
                with: #""expect": { "error": "needsAuthentication", "retryAfterSeconds": 1 }"#
            ),
        ]

        for mutation in mutations {
            #expect(throws: ProviderError.self) {
                try DeepInfraFixture.parse(Data(mutation.utf8), requestID: "checklist")
            }
        }

        let falseTransport = #"{"description":"x","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"checklist":{"transportError":false}},"expect":{"error":"network"}}"#
        #expect(throws: ProviderError.self) {
            try DeepInfraFixture.parse(Data(falseTransport.utf8), requestID: "checklist")
        }
    }

    @Test func fixtureParserRejectsInvalidStatusAndRetryNumbers() throws {
        let root = Self.repositoryRoot.appendingPathComponent("providers/conformance/deepinfra", isDirectory: true)
        let typical = String(decoding: try Data(contentsOf: root.appendingPathComponent("typical.json")), as: UTF8.self)
        let rateLimited = String(decoding: try Data(contentsOf: root.appendingPathComponent("rate-limited.json")), as: UTF8.self)
        let overOneWeek = String(Int(HTTPResponse.maximumRetryAfter) + 1)
        let mutations: [(source: String, json: String)] = [
            (typical, typical.replacingOccurrences(of: #""status": 200"#, with: #""status": true"#)),
            (typical, typical.replacingOccurrences(of: #""status": 200"#, with: #""status": 200.5"#)),
            (typical, typical.replacingOccurrences(of: #""status": 200"#, with: #""status": 600"#)),
            (rateLimited, rateLimited.replacingOccurrences(of: #""retryAfterSeconds": 120"#, with: #""retryAfterSeconds": -1"#)),
            (rateLimited, rateLimited.replacingOccurrences(of: #""retryAfterSeconds": 120"#, with: #""retryAfterSeconds": \#(overOneWeek)"#)),
        ]

        for mutation in mutations {
            #expect(mutation.json != mutation.source)
            #expect(throws: ProviderError.self) {
                try DeepInfraFixture.parse(Data(mutation.json.utf8), requestID: "checklist")
            }
        }
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../", isDirectory: true).standardizedFileURL
    }

    private static func loadDefinition() throws -> DeepInfraDefinition {
        try DeepInfraDefinition.parse(
            Data(contentsOf: repositoryRoot.appendingPathComponent("providers/definitions/deepinfra.json"))
        )
    }

    private static func httpClient(
        for response: DeepInfraFixture.Response,
        status overrideStatus: Int? = nil,
        body overrideBody: Data? = nil,
        headers overrideHeaders: [String: String]? = nil
    ) -> FakeHTTPClient {
        let client = FakeHTTPClient()
        client.on("GET", urlContaining: "https://api.deepinfra.com/payment/checklist") { _ in
            if response.transportError {
                throw ProviderError.network("Fixture transport failure.")
            }
            guard let status = overrideStatus ?? response.status,
                  let body = overrideBody ?? response.body else {
                throw ProviderError.network("Fixture response is incomplete.")
            }
            let headers = (overrideHeaders ?? response.headers).reduce(into: [String: String]()) {
                $0[$1.key.lowercased()] = $1.value
            }
            return HTTPResponse(status: status, headers: headers, body: body)
        }
        return client
    }

    private static func outcome(
        definition: DeepInfraDefinition,
        status: Int = 200,
        headers: [String: String] = [:],
        body: String
    ) async -> Result<DeepInfraReading, ProviderError> {
        let response = DeepInfraFixture.Response(
            transportError: false,
            status: status,
            headers: headers.reduce(into: [:]) { $0[$1.key.lowercased()] = $1.value },
            body: Data(body.utf8)
        )
        return await outcome(definition: definition, secret: fixtureSecret, http: httpClient(for: response))
    }

    private static func outcome(
        definition: DeepInfraDefinition,
        secret: String,
        http: FakeHTTPClient
    ) async -> Result<DeepInfraReading, ProviderError> {
        do {
            return .success(try await DeepInfraInterpreter.read(definition: definition, secret: secret, using: http))
        } catch let error as ProviderError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.network("Unexpected cancellation in offline fixture."))
        } catch {
            return .failure(.network("Unexpected failure in offline fixture."))
        }
    }

    private static var fixtureSecret: String { "deepinfra-fixture-secret-do-not-log" }

    private static func redacted(
        _ request: HTTPRequest,
        id: String,
        secret: String
    ) -> DeepInfraFixture.ExpectedRequest {
        DeepInfraFixture.ExpectedRequest(
            id: id,
            method: request.method,
            url: request.url.absoluteString,
            headers: request.headers.mapValues { $0.replacingOccurrences(of: secret, with: "<secret>") }
        )
    }

    private static func matches(_ error: ProviderError, name: String, retryAfter: Double?) -> Bool {
        switch (name, error) {
        case ("needsAuthentication", .needsAuthentication), ("network", .network),
             ("unavailable", .unavailable), ("invalidResponse", .invalidResponse):
            return retryAfter == nil
        case ("rateLimited", .rateLimited(let actual)):
            return actual == retryAfter
        default:
            return false
        }
    }

    private static func isInvalidResponse(_ result: Result<DeepInfraReading, ProviderError>) -> Bool {
        if case .failure(.invalidResponse) = result { return true }
        return false
    }

    private static func isUnavailable(_ result: Result<DeepInfraReading, ProviderError>) -> Bool {
        if case .failure(.unavailable) = result { return true }
        return false
    }

    private static func isAuthenticationFailure(_ result: Result<DeepInfraReading, ProviderError>) -> Bool {
        if case .failure(.needsAuthentication) = result { return true }
        return false
    }

    private static func isNetwork(_ result: Result<DeepInfraReading, ProviderError>) -> Bool {
        if case .failure(.network) = result { return true }
        return false
    }

    private static func isRateLimited(
        _ result: Result<DeepInfraReading, ProviderError>,
        retryAfter: Double?
    ) -> Bool {
        if case .failure(.rateLimited(let actual)) = result { return actual == retryAfter }
        return false
    }
}
