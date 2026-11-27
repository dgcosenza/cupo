import Foundation
import Testing
import CupoCore
import CupoTestSupport

/// Exercises the test-target-only StepFun interpreter against its checked-in fixtures.
@Suite struct StepFunFixtureInterpreterTests {
    private let fixtureSecret = "stepfun-fixture-secret-do-not-log"

    @Test func allSixFixturesMatchReadingsErrorsAndRedactedRequests() async throws {
        let root = Self.repositoryRoot
        let definition = try StepFunDefinition.parse(
            Data(contentsOf: root.appendingPathComponent("providers/definitions/stepfun.json"))
        )
        let directory = root.appendingPathComponent("providers/conformance/stepfun", isDirectory: true)
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let expectedNames = [
            "auth-failure.json", "invalid.json", "oddest.json", "server-error.json", "typical.json",
            "zero-balance.json",
        ]
        #expect(fixtures.map(\.lastPathComponent) == expectedNames)

        var requestExpectationSeen = false
        for url in fixtures {
            let fixture = try StepFunFixture.parse(Data(contentsOf: url), requestID: definition.request.id)
            let http = Self.httpClient(for: fixture.response)
            let outcome = await Self.outcome(definition: definition, secret: fixtureSecret, http: http)

            switch (fixture.expected, outcome) {
            case (.error(let name, let retryAfter), .failure(let error)):
                #expect(Self.matches(error, name: name, retryAfterSeconds: retryAfter))
                #expect(!error.message.contains(fixtureSecret))
            case (.reading(let expected), .success(let reading)):
                if expected.comparesPlan {
                    #expect(reading.plan == expected.plan)
                }
                if expected.comparesWindows {
                    #expect(reading.windows.isEmpty)
                }
                if let facts = expected.facts {
                    #expect(reading.facts == facts)
                }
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
                #expect(request.url.absoluteString == "https://api.stepfun.com/v1/accounts")
                #expect(request.body == nil)
                #expect(request.headers["Authorization"] == "Bearer \(fixtureSecret)")
                #expect(!request.url.absoluteString.contains(fixtureSecret))
            }
        }
        #expect(requestExpectationSeen)
    }

    @Test func numberFormattingAndFirstLetterCapitalizationAreExact() {
        #expect(StepFunInterpreter.renderNumber(0) == "0")
        #expect(StepFunInterpreter.renderNumber(26.0) == "26")
        #expect(StepFunInterpreter.renderNumber(1_234.5) == "1,234.5")
        #expect(StepFunInterpreter.renderNumber(25_000) == "25,000")
        #expect(StepFunInterpreter.renderNumber(1_234.567) == "1,234.57")
        #expect(StepFunInterpreter.renderNumber(1.125) == "1.12")
        #expect(StepFunInterpreter.renderNumber(1.375) == "1.38")
        #expect(StepFunInterpreter.renderNumber(.infinity) == nil)

        #expect(StepFunInterpreter.capitalizeFirstLetter("prepaid") == "Prepaid")
        #expect(StepFunInterpreter.capitalizeFirstLetter("postpaid") == "Postpaid")
        #expect(StepFunInterpreter.capitalizeFirstLetter("pREpaid account") == "PREpaid account")
        #expect(StepFunInterpreter.capitalizeFirstLetter("  pREpaid") == "  PREpaid")
        #expect(StepFunInterpreter.capitalizeFirstLetter("(prepaid)") == "(Prepaid)")
        #expect(StepFunInterpreter.capitalizeFirstLetter("") == "")
        #expect(StepFunInterpreter.render(.number(26), style: .capitalized) == nil)
    }

    @Test func missingTypeLeavesNumericFactsAndZeroValuesIntact() async throws {
        let definition = try Self.loadDefinition()
        let outcome = await Self.outcome(
            definition: definition,
            body: #"{"balance":0,"total_cash_balance":0,"total_voucher_balance":0}"#
        )
        #expect(outcome == .success(StepFunReading(facts: [
            StepFunFactReading(label: "Available balance", value: "0"),
            StepFunFactReading(label: "Total top-ups", value: "0"),
            StepFunFactReading(label: "Total gifts", value: "0"),
        ])))

        let empty = await Self.outcome(definition: definition, body: #"{"balance":null,"type":false}"#)
        #expect(Self.isInvalidResponse(empty))
    }

    @Test func emptySecretNeverSendsARequest() async throws {
        let definition = try Self.loadDefinition()
        let http = Self.httpClient(
            for: StepFunFixture.Response(status: 200, headers: [:], body: Data(#"{"balance":1}"#.utf8))
        )
        let outcome = await Self.outcome(definition: definition, secret: "", http: http)
        #expect(Self.isAuthenticationFailure(outcome))
        #expect(http.requests.isEmpty)
    }

    @Test func schemaErrorVariantsOptionalExpectFieldsAndNumericStringsAreHandled() async throws {
        let definition = try Self.loadDefinition()

        let forbidden = await Self.outcome(
            definition: definition,
            response: StepFunFixture.Response(
                status: 403,
                headers: [:],
                body: Data("Forbidden".utf8)
            )
        )
        #expect(Self.matches(forbidden, name: "needsAuthentication", retryAfterSeconds: nil))

        let rateLimited = try Self.parseFixture(
            #"{"description":"Synthetic 429 response.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"account":{"status":429,"headers":{"Retry-After":"120"},"bodyText":"Too Many Requests"}},"expect":{"error":"rateLimited","retryAfterSeconds":120}}"#
        )
        let rateLimitedOutcome = await Self.outcome(
            definition: definition,
            secret: fixtureSecret,
            http: Self.httpClient(for: rateLimited.response)
        )
        #expect(Self.matches(rateLimitedOutcome, name: "rateLimited", retryAfterSeconds: 120))

        let unavailable = try Self.parseFixture(
            #"{"description":"Synthetic unknown status.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"account":{"status":418,"bodyText":"No teapot"}},"expect":{"error":"unavailable"}}"#
        )
        let unavailableOutcome = await Self.outcome(
            definition: definition,
            secret: fixtureSecret,
            http: Self.httpClient(for: unavailable.response)
        )
        #expect(Self.matches(unavailableOutcome, name: "unavailable", retryAfterSeconds: nil))

        let transport = try Self.parseFixture(
            #"{"description":"Synthetic transport failure.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"account":{"transportError":true}},"expect":{"error":"network"}}"#
        )
        let transportOutcome = await Self.outcome(
            definition: definition,
            secret: fixtureSecret,
            http: Self.httpClient(for: transport.response)
        )
        #expect(Self.matches(transportOutcome, name: "network", retryAfterSeconds: nil))

        let nonJSON = await Self.outcome(
            definition: definition,
            response: StepFunFixture.Response(
                status: 200,
                headers: [:],
                body: Data("<html>Service page</html>".utf8)
            )
        )
        #expect(Self.isInvalidResponse(nonJSON))

        let numericString = await Self.outcome(
            definition: definition,
            body: #"{"balance":"1.25"}"#
        )
        guard case .success(let reading) = numericString else {
            #expect(Bool(false), "A numeric string should render as a number fact")
            return
        }
        #expect(reading.facts == [StepFunFactReading(label: "Available balance", value: "1.25")])

        let optionalExpectFields = try Self.parseFixture(
            #"{"description":"Only facts are compared.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"account":{"status":200,"body":{"balance":1}}},"expect":{"facts":[{"label":"Available balance","value":"1"}]}}"#
        )
        guard case .reading(let expected) = optionalExpectFields.expected else {
            #expect(Bool(false), "A partial reading expectation should parse")
            return
        }
        #expect(!expected.comparesPlan)
        #expect(!expected.comparesWindows)
        #expect(expected.facts == [StepFunFactReading(label: "Available balance", value: "1")])

        let nullPlan = try Self.parseFixture(
            #"{"description":"The provider has no plan name.","now":"2026-10-12T15:00:00Z","settings":{},"responses":{"account":{"status":200,"body":{"balance":1}}},"expect":{"plan":null}}"#
        )
        guard case .reading(let planExpectation) = nullPlan.expected else {
            #expect(Bool(false), "A null plan expectation should parse")
            return
        }
        #expect(planExpectation.comparesPlan)
        #expect(planExpectation.plan == nil)
    }

    @Test func definitionRejectsUnsupportedStepFunSyntax() throws {
        let url = Self.repositoryRoot.appendingPathComponent("providers/definitions/stepfun.json")
        let original = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        let mutations: [(name: String, json: String)] = [
            ("provider ID", original.replacingOccurrences(of: #""id": "stepfun""#, with: #""id": "other""#)),
            ("schema type", original.replacingOccurrences(of: #""schema": 1"#, with: #""schema": "1""#)),
            ("fallback symbol", original.replacingOccurrences(of: #""fallbackSymbol": "creditcard""#, with: #""fallbackSymbol": "arrow.left""#)),
            ("documentation scheme", original.replacingOccurrences(of: "https://platform.stepfun.com", with: "http://platform.stepfun.com")),
            ("request URL", original.replacingOccurrences(of: "https://api.stepfun.com/v1/accounts", with: "https://other.example/v1/accounts")),
            ("request method", original.replacingOccurrences(of: #""method": "GET""#, with: #""method": "POST""#)),
            ("authorization template", original.replacingOccurrences(of: #""Bearer {{secret}}""#, with: #""Bearer {{secret}}-extra""#)),
            ("environment fallback", original.replacingOccurrences(of: #""env": []"#, with: #""env": ["STEPFUN_API_KEY"]"#)),
            ("settings", original.replacingOccurrences(of: #""settings": []"#, with: #""settings": [{"key":"region"}]"#)),
            ("capitalized style", original.replacingOccurrences(of: #""style": "capitalized""#, with: #""style": "text""#)),
            ("fact path", original.replacingOccurrences(of: #""path": "balance""#, with: #""path": "other_balance""#)),
            ("unsupported scale", original.replacingOccurrences(of: #""path": "balance""#, with: #""path": "balance", "scale": 0.01"#)),
            ("unknown root key", original.replacingOccurrences(of: #""schema": 1,"#, with: #""schema": 1, "futureKey": true,"#)),
            ("windows", original.replacingOccurrences(of: #""windows": []"#, with: #""windows": [{"id":"unsupported"}]"#)),
        ]

        let accepted = mutations.compactMap { mutation -> String? in
            guard mutation.json != original else { return "\(mutation.name) mutation did not apply" }
            do {
                _ = try StepFunDefinition.parse(Data(mutation.json.utf8))
                return mutation.name
            } catch {
                return nil
            }
        }
        #expect(accepted.isEmpty)
    }

    @Test func fixtureParserRejectsUnknownAndConflictingFields() throws {
        let directory = Self.repositoryRoot.appendingPathComponent("providers/conformance/stepfun", isDirectory: true)
        let typical = String(decoding: try Data(contentsOf: directory.appendingPathComponent("typical.json")), as: UTF8.self)
        let invalid = String(decoding: try Data(contentsOf: directory.appendingPathComponent("invalid.json")), as: UTF8.self)
        let mutations = [
            typical.replacingOccurrences(
                of: #""description": "26.5 available, 100 topped up, 25 gifted, a prepaid account; the key is sent as a bearer token.","#,
                with: #""description": "26.5 available, 100 topped up, 25 gifted, a prepaid account; the key is sent as a bearer token.", "future": true,"#
            ),
            typical.replacingOccurrences(of: #""now": "2026-10-12T15:00:00Z""#, with: #""now": "not a timestamp""#),
            typical.replacingOccurrences(of: #""status": 200"#, with: #""status": "200""#),
            invalid.replacingOccurrences(
                of: #""status": 200,"#,
                with: #""status": 200, "bodyText": "duplicate encoding","# 
            ),
        ]
        for mutation in mutations {
            #expect(throws: ProviderError.self) {
                try StepFunFixture.parse(Data(mutation.utf8), requestID: "account")
            }
        }

        for status in [99, 600] {
            let mutation = typical.replacingOccurrences(
                of: #""status": 200"#,
                with: "\"status\": \(status)"
            )
            #expect(mutation != typical)
            #expect(throws: ProviderError.self) {
                try StepFunFixture.parse(Data(mutation.utf8), requestID: "account")
            }
        }

        for status in ["true", "200.5"] {
            let mutation = typical.replacingOccurrences(
                of: #""status": 200"#,
                with: "\"status\": \(status)"
            )
            #expect(mutation != typical)
            #expect(throws: ProviderError.self) {
                try StepFunFixture.parse(Data(mutation.utf8), requestID: "account")
            }
        }
    }

    @Test func fixtureParserRejectsEmptyReadingExpectation() {
        let fixture = """
        {
          "description": "an empty expected reading",
          "now": "2026-10-12T15:00:00Z",
          "settings": {},
          "responses": {
            "account": { "status": 200, "body": {} }
          },
          "expect": {}
        }
        """
        #expect(throws: ProviderError.self) {
            try Self.parseFixture(fixture)
        }
    }

    @Test func fixtureParserEnforcesRetryAfterBounds() throws {
        let atLimit = try Self.parseFixture(Self.rateLimitFixture(retryAfterSeconds: "604800"))
        if case .error(let name, let seconds) = atLimit.expected {
            #expect(name == "rateLimited")
            #expect(seconds == HTTPResponse.maximumRetryAfter)
        } else {
            #expect(Bool(false), "the boundary fixture should be a rate limit error")
        }

        for seconds in ["-1", "604801"] {
            #expect(throws: ProviderError.self) {
                try Self.parseFixture(Self.rateLimitFixture(retryAfterSeconds: seconds))
            }
        }
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../", isDirectory: true).standardizedFileURL
    }

    private static func loadDefinition() throws -> StepFunDefinition {
        try StepFunDefinition.parse(
            Data(contentsOf: repositoryRoot.appendingPathComponent("providers/definitions/stepfun.json"))
        )
    }

    private static func parseFixture(_ rawJSON: String) throws -> StepFunFixture {
        try StepFunFixture.parse(Data(rawJSON.utf8), requestID: "account")
    }

    private static func rateLimitFixture(retryAfterSeconds: String) -> String {
        """
        {
          "description": "synthetic rate limit boundary",
          "now": "2026-10-12T15:00:00Z",
          "settings": {},
          "responses": {
            "account": {
              "status": 429,
              "headers": { "Retry-After": "60" },
              "bodyText": "Too many requests"
            }
          },
          "expect": { "error": "rateLimited", "retryAfterSeconds": \(retryAfterSeconds) }
        }
        """
    }

    private static func httpClient(for response: StepFunFixture.Response) -> FakeHTTPClient {
        let client = FakeHTTPClient()
        client.on("GET", urlContaining: "https://api.stepfun.com/v1/accounts") { _ in
            if response.transportError {
                throw ProviderError.network("Synthetic offline fixture transport error.")
            }
            guard let status = response.status else {
                throw ProviderError.network("Synthetic offline fixture omitted its status.")
            }
            return HTTPResponse(status: status, headers: response.headers, body: response.body)
        }
        return client
    }

    private static func outcome(
        definition: StepFunDefinition,
        body: String
    ) async -> Result<StepFunReading, ProviderError> {
        let response = StepFunFixture.Response(status: 200, headers: [:], body: Data(body.utf8))
        return await outcome(definition: definition, secret: fixtureSecret, http: httpClient(for: response))
    }

    private static func outcome(
        definition: StepFunDefinition,
        response: StepFunFixture.Response
    ) async -> Result<StepFunReading, ProviderError> {
        await outcome(definition: definition, secret: fixtureSecret, http: httpClient(for: response))
    }

    private static func outcome(
        definition: StepFunDefinition,
        secret: String,
        http: FakeHTTPClient
    ) async -> Result<StepFunReading, ProviderError> {
        do {
            return .success(try await StepFunInterpreter.read(definition: definition, secret: secret, using: http))
        } catch let error as ProviderError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.network("Unexpected cancellation in offline fixture."))
        } catch {
            return .failure(.network("Unexpected failure in offline fixture."))
        }
    }

    private static var fixtureSecret: String { "stepfun-fixture-secret-do-not-log" }

    private static func redacted(
        _ request: HTTPRequest,
        id: String,
        secret: String
    ) -> StepFunFixture.ExpectedRequest {
        StepFunFixture.ExpectedRequest(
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
        case ("needsAuthentication", .needsAuthentication),
             ("network", .network),
             ("unavailable", .unavailable),
             ("invalidResponse", .invalidResponse):
            true
        case ("rateLimited", .rateLimited(let actual)):
            if let expected = retryAfterSeconds, let actual {
                abs(actual - expected) < 0.001
            } else {
                actual == nil && retryAfterSeconds == nil
            }
        default:
            false
        }
    }

    private static func matches(
        _ result: Result<StepFunReading, ProviderError>,
        name: String,
        retryAfterSeconds: Double?
    ) -> Bool {
        guard case .failure(let error) = result else { return false }
        return matches(error, name: name, retryAfterSeconds: retryAfterSeconds)
    }

    private static func isAuthenticationFailure(_ result: Result<StepFunReading, ProviderError>) -> Bool {
        if case .failure(.needsAuthentication) = result { return true }
        return false
    }

    private static func isInvalidResponse(_ result: Result<StepFunReading, ProviderError>) -> Bool {
        if case .failure(.invalidResponse) = result { return true }
        return false
    }
}
