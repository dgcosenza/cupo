import Foundation
import Testing
import CupoCore
import CupoTestSupport

/// Exercises the test-target-only Resemble AI interpreter against its checked-in conformance fixtures.
@Suite struct ResembleAIFixtureInterpreterTests {
    private let fixtureSecret = "resemble-fixture-secret-do-not-log"

    @Test func allEightFixturesMatchReadingsErrorsAndRedactedRequests() async throws {
        let definition = try Self.loadDefinition()
        let directory = Self.repositoryRoot.appendingPathComponent("providers/conformance/resemble-ai", isDirectory: true)
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let expectedNames = [
            "auth-failure.json", "billing-forbidden.json", "invalid.json", "not-json.json",
            "partial-wallet.json", "rate-limited.json", "server-error.json", "typical.json",
        ]
        #expect(fixtures.map(\.lastPathComponent) == expectedNames)

        var requestExpectationSeen = false
        for url in fixtures {
            let fixture = try ResembleAIFixture.parse(Data(contentsOf: url))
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
                #expect(request.url.absoluteString == "https://app.resemble.ai/billing/api/v1/wallet")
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

    @Test func yesNoAcceptsOnlyJSONBooleansAndPreservesBothValues() {
        #expect(ResembleAIInterpreter.render(.bool(true), style: .yesNo) == "Yes")
        #expect(ResembleAIInterpreter.render(.bool(false), style: .yesNo) == "No")
        #expect(ResembleAIInterpreter.render(.string("true"), style: .yesNo) == nil)
        #expect(ResembleAIInterpreter.render(.number(1), style: .yesNo) == nil)
        #expect(ResembleAIInterpreter.render(.null, style: .yesNo) == nil)
        #expect(ResembleAIInterpreter.render(.bool(false), style: .number) == nil)
        #expect(ResembleAIInterpreter.render(.string("110.00"), style: .number) == "110")
        #expect(ResembleAIInterpreter.render(.string("1e3"), style: .number) == "1,000")
        #expect(ResembleAIInterpreter.render(.string("not a number"), style: .number) == nil)
    }

    @Test func missingNullAndWrongTypeValuesAreOmittedAndZeroIsKept() async throws {
        let definition = try Self.loadDefinition()
        let cases: [(String, [ResembleAIFactReading])] = [
            (#"{"wallet":{"balance_dollars":0}}"#, [ResembleAIFactReading(label: "Total balance (dollars)", value: "0")]),
            (#"{"wallet":{"balance_dollars":0,"low_balance":null}}"#, [ResembleAIFactReading(label: "Total balance (dollars)", value: "0")]),
            (#"{"wallet":{"balance_dollars":0,"low_balance":"false"}}"#, [ResembleAIFactReading(label: "Total balance (dollars)", value: "0")]),
            (#"{"wallet":{"balance_dollars":0,"low_balance":2}}"#, [ResembleAIFactReading(label: "Total balance (dollars)", value: "0")]),
            (
                #"{"wallet":{"balance_dollars":"12.5","low_balance":true}}"#,
                [
                    ResembleAIFactReading(label: "Total balance (dollars)", value: "12.5"),
                    ResembleAIFactReading(label: "Low balance", value: "Yes"),
                ]
            ),
            (
                #"{"wallet":{"balance_dollars":"bad","low_balance":true}}"#,
                [ResembleAIFactReading(label: "Low balance", value: "Yes")]
            ),
        ]

        for (body, expectedFacts) in cases {
            let outcome = await Self.outcome(definition: definition, body: body)
            guard case .success(let reading) = outcome else {
                #expect(Bool(false), "A partially valid wallet should retain its supported facts")
                continue
            }
            #expect(reading.facts == expectedFacts)
        }

        let noFacts = await Self.outcome(
            definition: definition,
            body: #"{"wallet":{"balance_dollars":"bad","low_balance":"false"}}"#
        )
        #expect(Self.isInvalidResponse(noFacts))
    }

    @Test func numberFormattingMatchesTheSchema() {
        #expect(ResembleAIInterpreter.renderNumber(0) == "0")
        #expect(ResembleAIInterpreter.renderNumber(12.5) == "12.5")
        #expect(ResembleAIInterpreter.renderNumber(187.25) == "187.25")
        #expect(ResembleAIInterpreter.renderNumber(1_234.567) == "1,234.57")
        #expect(ResembleAIInterpreter.renderNumber(1.125) == "1.12")
        #expect(ResembleAIInterpreter.renderNumber(1.375) == "1.38")
        #expect(ResembleAIInterpreter.renderNumber(.infinity) == nil)
    }

    @Test func emptySecretNeverSendsARequest() async throws {
        let definition = try Self.loadDefinition()
        let http = Self.httpClient(
            for: ResembleAIFixture.Response(status: 200, headers: [:], body: Data(#"{"wallet":{"low_balance":false}}"#.utf8))
        )
        let outcome = await Self.outcome(definition: definition, secret: "", http: http)
        #expect(Self.isAuthenticationFailure(outcome))
        #expect(http.requests.isEmpty)
    }

    @Test func unavailableTransportAndOptionalRetryErrorsFollowTheSchema() async throws {
        let definition = try Self.loadDefinition()
        let unavailableFixture = try Self.parseFixture(
            #"{"description":"Unknown endpoint status.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"wallet":{"status":404,"body":{}}},"expect":{"error":"unavailable"}}"#
        )
        let unavailable = await Self.outcome(
            definition: definition,
            secret: fixtureSecret,
            http: Self.httpClient(for: unavailableFixture.response)
        )
        guard case .failure(let unavailableError) = unavailable else {
            #expect(Bool(false), "An unrecognized HTTP status should be unavailable")
            return
        }
        #expect(Self.matches(unavailableError, name: "unavailable", retryAfterSeconds: nil))

        let rateLimitedFixture = try Self.parseFixture(
            #"{"description":"Rate limit without a delay.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"wallet":{"status":429,"body":{}}},"expect":{"error":"rateLimited"}}"#
        )
        let rateLimited = await Self.outcome(
            definition: definition,
            secret: fixtureSecret,
            http: Self.httpClient(for: rateLimitedFixture.response)
        )
        guard case .failure(let rateLimitedError) = rateLimited else {
            #expect(Bool(false), "A rate limit without Retry-After should still be rate limited")
            return
        }
        #expect(Self.matches(rateLimitedError, name: "rateLimited", retryAfterSeconds: nil))

        let transportFixture = try Self.parseFixture(
            #"{"description":"A transport failure.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"wallet":{"transportError":true}},"expect":{"error":"network"}}"#
        )
        let transport = await Self.outcome(
            definition: definition,
            secret: fixtureSecret,
            http: Self.httpClient(for: transportFixture.response)
        )
        guard case .failure(let transportError) = transport else {
            #expect(Bool(false), "A scripted transport failure should map to network")
            return
        }
        #expect(Self.matches(transportError, name: "network", retryAfterSeconds: nil))
    }

    @Test func unsupportedDefinitionAndFixtureMutationsAreRejected() throws {
        let definitionURL = Self.repositoryRoot.appendingPathComponent("providers/definitions/resemble-ai.json")
        let originalDefinition = String(decoding: try Data(contentsOf: definitionURL), as: UTF8.self)
        let definitionMutations: [(name: String, value: String)] = [
            ("provider ID", originalDefinition.replacingOccurrences(of: #""id": "resemble-ai""#, with: #""id": "other""#)),
            ("schema type", originalDefinition.replacingOccurrences(of: #""schema": 1"#, with: #""schema": "1""#)),
            ("display name", originalDefinition.replacingOccurrences(of: #""displayName": "Resemble AI""#, with: #""displayName": "Other""#)),
            ("status", originalDefinition.replacingOccurrences(of: #""status": "experimental""#, with: #""status": "verified""#)),
            ("documentation", originalDefinition.replacingOccurrences(of: "https://docs.resemble.ai", with: "https://other.example")),
            ("tint", originalDefinition.replacingOccurrences(of: ##""tintHex": "#9A3412""##, with: ##""tintHex": "#000000""##)),
            ("request method", originalDefinition.replacingOccurrences(of: #""method": "GET""#, with: #""method": "POST""#)),
            ("yesNo style", originalDefinition.replacingOccurrences(of: #""style": "yesNo""#, with: #""style": "boolean""#)),
            ("unknown key", originalDefinition.replacingOccurrences(of: #""schema": 1,"#, with: #""schema": 1, "futureKey": true,"#)),
        ]
        for mutation in definitionMutations {
            #expect(mutation.value != originalDefinition, "\(mutation.name) mutation did not apply")
            #expect(throws: ProviderError.self) {
                try ResembleAIDefinition.parse(Data(mutation.value.utf8))
            }
        }

        let fixtureURL = Self.repositoryRoot.appendingPathComponent(
            "providers/conformance/resemble-ai/typical.json"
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
                try ResembleAIFixture.parse(Data(mutation.utf8))
            }
        }
    }

    @Test func fixtureParserRejectsStatusesOutsideSchemaRange() throws {
        let fixtureURL = Self.repositoryRoot.appendingPathComponent(
            "providers/conformance/resemble-ai/typical.json"
        )
        let original = String(decoding: try Data(contentsOf: fixtureURL), as: UTF8.self)

        for status in [99, 600] {
            let mutation = original.replacingOccurrences(
                of: #""status": 200"#,
                with: #""status": \#(status)"#
            )
            #expect(mutation != original)
            #expect(throws: ProviderError.self) {
                try ResembleAIFixture.parse(Data(mutation.utf8))
            }
        }
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../", isDirectory: true).standardizedFileURL
    }

    private static func loadDefinition() throws -> ResembleAIDefinition {
        try ResembleAIDefinition.parse(
            Data(contentsOf: repositoryRoot.appendingPathComponent("providers/definitions/resemble-ai.json"))
        )
    }

    private static func parseFixture(_ rawJSON: String) throws -> ResembleAIFixture {
        try ResembleAIFixture.parse(Data(rawJSON.utf8))
    }

    private static func httpClient(for response: ResembleAIFixture.Response) -> FakeHTTPClient {
        let client = FakeHTTPClient()
        client.on("GET", urlContaining: "https://app.resemble.ai/billing/api/v1/wallet") { _ in
            if response.transportError {
                throw ProviderError.network("Synthetic offline fixture transport error.")
            }
            return HTTPResponse(status: response.status, headers: response.headers, body: response.body)
        }
        return client
    }

    private static func outcome(
        definition: ResembleAIDefinition,
        body: String
    ) async -> Result<ResembleAIReading, ProviderError> {
        let response = ResembleAIFixture.Response(status: 200, headers: [:], body: Data(body.utf8))
        return await outcome(definition: definition, secret: fixtureSecret, http: httpClient(for: response))
    }

    private static func outcome(
        definition: ResembleAIDefinition,
        secret: String,
        http: FakeHTTPClient
    ) async -> Result<ResembleAIReading, ProviderError> {
        do {
            return .success(try await ResembleAIInterpreter.read(definition: definition, secret: secret, using: http))
        } catch let error as ProviderError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.network("Unexpected cancellation in offline fixture."))
        } catch {
            return .failure(.network("Unexpected failure in offline fixture."))
        }
    }

    private static var fixtureSecret: String { "resemble-fixture-secret-do-not-log" }

    private static func redacted(
        _ request: HTTPRequest,
        id: String,
        secret: String
    ) -> ResembleAIFixture.ExpectedRequest {
        ResembleAIFixture.ExpectedRequest(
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
        case ("needsAuthentication", .needsAuthentication), ("network", .network),
             ("invalidResponse", .invalidResponse):
            retryAfterSeconds == nil
        case ("unavailable", .unavailable):
            retryAfterSeconds == nil
        case ("rateLimited", .rateLimited(let retryAfter)):
            retryAfter == retryAfterSeconds
        default:
            false
        }
    }

    private static func isAuthenticationFailure(
        _ result: Result<ResembleAIReading, ProviderError>
    ) -> Bool {
        if case .failure(.needsAuthentication) = result { return true }
        return false
    }

    private static func isInvalidResponse(_ result: Result<ResembleAIReading, ProviderError>) -> Bool {
        if case .failure(.invalidResponse) = result { return true }
        return false
    }
}
