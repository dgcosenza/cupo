import Foundation
import Testing
import CupoCore
import CupoTestSupport

/// Exercises the test-target-only Z.AI evaluator against its checked-in conformance fixtures.
@Suite struct ZAIFixtureInterpreterTests {
    private static let endpoint = "https://api.z.ai/api/monitor/usage/quota/limit"
    private static let fixtureSecret = "zai-fixture-secret-do-not-log"

    @Test func allNineFixturesMatchReadingsErrorsAndRedactedRequests() async throws {
        let definition = try Self.loadDefinition()
        let directory = Self.repositoryRoot.appendingPathComponent("providers/conformance/zai", isDirectory: true)
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let expectedNames = [
            "at-limit.json", "auth-failure.json", "empty-list.json", "not-json.json", "oddest.json",
            "rate-limited.json", "server-error.json", "several-token-entries.json", "typical.json",
        ]
        #expect(fixtures.map(\.lastPathComponent) == expectedNames)

        var requestExpectationSeen = false
        for url in fixtures {
            let fixture = try ZAIFixture.parse(Data(contentsOf: url))
            let http = Self.httpClient(for: fixture.response)
            let outcome = await Self.outcome(definition: definition, http: http)

            switch (fixture.expected, outcome) {
            case (.error(let name, let retryAfter), .failure(let error)):
                #expect(Self.matches(error, name: name, retryAfterSeconds: retryAfter))
                #expect(!error.message.contains(Self.fixtureSecret))
            case (.reading(let expectedWindows), .success(let reading)):
                #expect(reading.windows == expectedWindows)
            default:
                #expect(Bool(false), "\(url.lastPathComponent) returned the wrong result kind")
            }

            let requests = http.requests
            #expect(requests.count == 1)
            for request in requests {
                #expect(request.method == "GET")
                #expect(request.url.absoluteString == Self.endpoint)
                #expect(request.body == nil)
                #expect(request.headers == [
                    "Authorization": Self.fixtureSecret,
                    "Accept-Language": "en-US,en",
                    "Content-Type": "application/json",
                ])
                #expect(!request.url.absoluteString.contains(Self.fixtureSecret))
            }

            if let expected = fixture.expectedRequests {
                requestExpectationSeen = true
                #expect(expected.count == requests.count)
                let redacted = requests.map { Self.redacted($0, secret: Self.fixtureSecret) }
                #expect(redacted == expected)
            }
        }
        #expect(requestExpectationSeen)
    }

    @Test func percentUsedAcceptsNumberAndNumericStringAndClampsFractions() async throws {
        let definition = try Self.loadDefinition()
        let cases: [(String, Double)] = [
            (#"{"data":{"limits":[{"type":"TOKENS_LIMIT","percentage":0}]}}"#, 0),
            (#"{"data":{"limits":[{"type":"TOKENS_LIMIT","percentage":"17.2"}]}}"#, 0.172),
            (#"{"data":{"limits":[{"type":"TOKENS_LIMIT","percentage":-5}]}}"#, 0),
            (#"{"data":{"limits":[{"type":"TOKENS_LIMIT","percentage":105}]}}"#, 1),
        ]

        for (body, expectedFraction) in cases {
            let result = await Self.outcome(definition: definition, body: body)
            guard case .success(let reading) = result,
                  let window = reading.windows.first else {
                #expect(Bool(false), "A numeric percentage should produce a window")
                continue
            }
            #expect(reading.windows.count == 1)
            #expect(abs(window.usedFraction - expectedFraction) < 0.000_000_001)
            #expect(window.durationSeconds == 18_000)
        }
    }

    @Test func firstMatchingSelectorSkipsDecoysAndDoesNotFallThroughFromInvalidFirstMatch() async throws {
        let definition = try Self.loadDefinition()
        let decoyFirst = await Self.outcome(
            definition: definition,
            body: #"{"data":{"limits":[{"type":"TIME_LIMIT","percentage":99},{"type":"TOKENS_LIMIT","percentage":25}]}}"#
        )
        #expect(Self.usedFraction(decoyFirst) == 0.25)

        let invalidFirstMatch = await Self.outcome(
            definition: definition,
            body: #"{"data":{"limits":[{"type":"TOKENS_LIMIT","percentage":null},{"type":"TOKENS_LIMIT","percentage":40}]}}"#
        )
        #expect(Self.isInvalidResponse(invalidFirstMatch))
    }

    @Test func missingNullAndWrongTypePercentagesLeaveNoReading() async throws {
        let definition = try Self.loadDefinition()
        let bodies = [
            #"{"data":{"limits":[]}}"#,
            #"{"data":{"limits":[{"type":"TIME_LIMIT","percentage":17}]}}"#,
            #"{"data":{"limits":[{"type":"TOKENS_LIMIT"}]}}"#,
            #"{"data":{"limits":[{"type":"TOKENS_LIMIT","percentage":null}]}}"#,
            #"{"data":{"limits":[{"type":"TOKENS_LIMIT","percentage":true}]}}"#,
            #"{"data":{"limits":[{"type":"TOKENS_LIMIT","percentage":"seventeen"}]}}"#,
            #"{}"#,
        ]
        for body in bodies {
            #expect(Self.isInvalidResponse(await Self.outcome(definition: definition, body: body)))
        }
    }

    @Test func statusMappingPrecedesBodyParsingAndRetryAfterIsPreserved() async throws {
        let definition = try Self.loadDefinition()
        let cases: [(Int, [String: String], String, String, Double?)] = [
            (401, [:], "not JSON", "needsAuthentication", nil),
            (403, [:], "not JSON", "needsAuthentication", nil),
            (429, ["retry-after": "300"], "not JSON", "rateLimited", 300),
            (503, [:], "not JSON", "network", nil),
            (599, [:], "not JSON", "network", nil),
            (404, [:], "not JSON", "unavailable", nil),
            (201, [:], "not JSON", "unavailable", nil),
        ]

        for (status, headers, body, name, retryAfter) in cases {
            let response = ZAIFixture.Response(
                status: status,
                headers: headers,
                body: Data(body.utf8),
                transportError: false
            )
            let result = await Self.outcome(definition: definition, response: response)
            #expect(Self.matches(result, name: name, retryAfterSeconds: retryAfter))
        }
    }

    @Test func transportFailureAndNonJSONSuccessMapToInvalidOutcomes() async throws {
        let definition = try Self.loadDefinition()
        let fixture = try Self.parseFixture(
            #"{"description":"Synthetic transport failure.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"quotaLimit":{"transportError":true}},"expect":{"error":"network"}}"#
        )
        #expect(Self.matches(
            await Self.outcome(definition: definition, response: fixture.response),
            name: "network",
            retryAfterSeconds: nil
        ))

        #expect(Self.isInvalidResponse(await Self.outcome(definition: definition, body: "<html>maintenance</html>")))
    }

    @Test func emptySecretNeverSendsARequest() async throws {
        let definition = try Self.loadDefinition()
        let http = Self.httpClient(
            for: ZAIFixture.Response(status: 200, headers: [:], body: Data("{}".utf8), transportError: false)
        )
        let result = await Self.outcome(definition: definition, secret: "", http: http)
        #expect(Self.isAuthenticationFailure(result))
        #expect(http.requests.isEmpty)
    }

    @Test func definitionParserRejectsUnsupportedProviderShape() throws {
        let url = Self.repositoryRoot.appendingPathComponent("providers/definitions/zai.json")
        let original = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        let mutations: [(String, String)] = [
            ("provider ID", original.replacingOccurrences(of: #""id": "zai""#, with: #""id": "other""#)),
            ("schema type", original.replacingOccurrences(of: #""schema": 1"#, with: #""schema": "1""#)),
            ("request endpoint", original.replacingOccurrences(of: Self.endpoint, with: "https://example.invalid/usage")),
            ("request method", original.replacingOccurrences(of: #""method": "GET""#, with: #""method": "POST""#)),
            ("raw authorization template", original.replacingOccurrences(of: #""Authorization": "{{secret}}""#, with: #""Authorization": "Bearer {{secret}}""#)),
            ("environment fallback", original.replacingOccurrences(of: #""env": []"#, with: #""env": ["ZAI_API_KEY"]"#)),
            ("selector path", original.replacingOccurrences(of: "data.limits[type=TOKENS_LIMIT].percentage", with: "data.limits[0].percentage")),
            ("unsupported selector scale", original.replacingOccurrences(of: #""path": "data.limits[type=TOKENS_LIMIT].percentage""#, with: #""path": "data.limits[type=TOKENS_LIMIT].percentage", "scale": 0.01""#)),
            ("unknown window key", original.replacingOccurrences(of: #""kind": "fiveHour","#, with: #""kind": "fiveHour", "future": true,"#)),
            ("unknown definition key", original.replacingOccurrences(of: #""schema": 1,"#, with: #""schema": 1, "futureKey": true,"#)),
        ]

        for (name, mutation) in mutations {
            #expect(mutation != original, "\(name) mutation did not apply")
            #expect(throws: ProviderError.self) {
                try ZAIDefinition.parse(Data(mutation.utf8))
            }
        }
    }

    @Test func fixtureParserRejectsUnknownWrongTypeConflictingAndOutOfRangeFields() throws {
        let fixtures = Self.repositoryRoot.appendingPathComponent("providers/conformance/zai", isDirectory: true)
        let typical = String(decoding: try Data(contentsOf: fixtures.appendingPathComponent("typical.json")), as: UTF8.self)
        let rateLimited = String(decoding: try Data(contentsOf: fixtures.appendingPathComponent("rate-limited.json")), as: UTF8.self)
        let atLimit = String(decoding: try Data(contentsOf: fixtures.appendingPathComponent("at-limit.json")), as: UTF8.self)
        let mutations: [(String, String)] = [
            ("unknown root key", typical.replacingOccurrences(of: #""settings": {},"#, with: #""settings": {}, "future": true,"#)),
            ("string status", typical.replacingOccurrences(of: #""status": 200"#, with: #""status": "200""#)),
            ("boolean status", typical.replacingOccurrences(of: #""status": 200"#, with: #""status": true"#)),
            ("fractional status", typical.replacingOccurrences(of: #""status": 200"#, with: #""status": 200.5"#)),
            ("body and bodyText", typical.replacingOccurrences(of: #""status": 200,"#, with: #""status": 200, "bodyText": "also text","#)),
            ("string Retry-After header", rateLimited.replacingOccurrences(of: #""Retry-After": "300""#, with: #""Retry-After": 300"#)),
            ("string retry expectation", rateLimited.replacingOccurrences(of: #""retryAfterSeconds": 300"#, with: #""retryAfterSeconds": "300""#)),
            ("null retry expectation", rateLimited.replacingOccurrences(of: #""retryAfterSeconds": 300"#, with: #""retryAfterSeconds": null"#)),
            ("negative retry expectation", rateLimited.replacingOccurrences(of: #""retryAfterSeconds": 300"#, with: #""retryAfterSeconds": -1"#)),
            ("retry beyond one week", rateLimited.replacingOccurrences(of: #""retryAfterSeconds": 300"#, with: #""retryAfterSeconds": 604801"#)),
            ("string expected fraction", atLimit.replacingOccurrences(of: #""usedFraction": 1"#, with: #""usedFraction": "1""#)),
            ("expected fraction above range", atLimit.replacingOccurrences(of: #""usedFraction": 1"#, with: #""usedFraction": 1.1"#)),
        ]

        for (name, mutation) in mutations {
            #expect(mutation != typical && mutation != rateLimited && mutation != atLimit,
                    "\(name) mutation did not apply")
            #expect(throws: ProviderError.self) {
                try ZAIFixture.parse(Data(mutation.utf8))
            }
        }

        for status in [99, 600] {
            let mutation = typical.replacingOccurrences(
                of: #""status": 200"#,
                with: #""status": \#(status)"#
            )
            #expect(mutation != typical)
            #expect(throws: ProviderError.self) {
                try ZAIFixture.parse(Data(mutation.utf8))
            }
        }

        let expectedRequestBlock = """
          "expectRequests": [
            {
              "id": "quotaLimit",
              "method": "GET",
              "url": "\(Self.endpoint)",
              "headers": {
                "Authorization": "<secret>",
                "Accept-Language": "en-US,en",
                "Content-Type": "application/json"
              }
            }
          ]
        """.trimmingCharacters(in: .newlines)
        let nullExpectedRequests = typical.replacingOccurrences(
            of: expectedRequestBlock,
            with: #"  "expectRequests": null"#
        )
        #expect(nullExpectedRequests != typical)
        #expect(throws: ProviderError.self) {
            try ZAIFixture.parse(Data(nullExpectedRequests.utf8))
        }
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../", isDirectory: true).standardizedFileURL
    }

    private static func loadDefinition() throws -> ZAIDefinition {
        try ZAIDefinition.parse(Data(contentsOf: repositoryRoot.appendingPathComponent("providers/definitions/zai.json")))
    }

    private static func parseFixture(_ json: String) throws -> ZAIFixture {
        try ZAIFixture.parse(Data(json.utf8))
    }

    private static func httpClient(for response: ZAIFixture.Response) -> FakeHTTPClient {
        let client = FakeHTTPClient()
        client.on("GET", urlContaining: endpoint) { _ in
            if response.transportError {
                throw ProviderError.network("Synthetic Z.AI fixture transport failure.")
            }
            return HTTPResponse(status: response.status, headers: response.headers, body: response.body)
        }
        return client
    }

    private static func outcome(
        definition: ZAIDefinition,
        body: String
    ) async -> Result<ZAIReading, ProviderError> {
        let response = ZAIFixture.Response(status: 200, headers: [:], body: Data(body.utf8), transportError: false)
        return await outcome(definition: definition, response: response)
    }

    private static func outcome(
        definition: ZAIDefinition,
        response: ZAIFixture.Response
    ) async -> Result<ZAIReading, ProviderError> {
        await outcome(definition: definition, secret: fixtureSecret, http: httpClient(for: response))
    }

    private static func outcome(
        definition: ZAIDefinition,
        secret: String = fixtureSecret,
        http: FakeHTTPClient
    ) async -> Result<ZAIReading, ProviderError> {
        do {
            return .success(try await ZAIInterpreter.read(definition: definition, secret: secret, using: http))
        } catch let error as ProviderError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.network("Unexpected cancellation in offline fixture."))
        } catch {
            return .failure(.network("Unexpected failure in offline fixture."))
        }
    }

    private static func redacted(_ request: HTTPRequest, secret: String) -> ZAIFixture.ExpectedRequest {
        ZAIFixture.ExpectedRequest(
            id: "quotaLimit",
            method: request.method,
            url: request.url.absoluteString,
            headers: request.headers.mapValues { $0.replacingOccurrences(of: secret, with: "<secret>") }
        )
    }

    private static func usedFraction(_ result: Result<ZAIReading, ProviderError>) -> Double? {
        guard case .success(let reading) = result else { return nil }
        return reading.windows.first?.usedFraction
    }

    private static func matches(_ error: ProviderError, name: String, retryAfterSeconds: Double?) -> Bool {
        switch (name, error) {
        case ("needsAuthentication", .needsAuthentication), ("network", .network),
             ("unavailable", .unavailable), ("invalidResponse", .invalidResponse):
            return retryAfterSeconds == nil
        case ("rateLimited", .rateLimited(let actual)):
            if let retryAfterSeconds, let actual {
                return abs(actual - retryAfterSeconds) < 0.001
            }
            return actual == nil && retryAfterSeconds == nil
        default:
            return false
        }
    }

    private static func matches(
        _ result: Result<ZAIReading, ProviderError>,
        name: String,
        retryAfterSeconds: Double?
    ) -> Bool {
        guard case .failure(let error) = result else { return false }
        return matches(error, name: name, retryAfterSeconds: retryAfterSeconds)
    }

    private static func isInvalidResponse(_ result: Result<ZAIReading, ProviderError>) -> Bool {
        guard case .failure(.invalidResponse) = result else { return false }
        return true
    }

    private static func isAuthenticationFailure(_ result: Result<ZAIReading, ProviderError>) -> Bool {
        guard case .failure(.needsAuthentication) = result else { return false }
        return true
    }
}
