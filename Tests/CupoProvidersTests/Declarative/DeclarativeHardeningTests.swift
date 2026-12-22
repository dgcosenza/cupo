import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

@Suite struct DeclarativeHardeningTests {
    private let secret = "sk-test-secret-do-not-leak"
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - Item 1: parser rejects {{secret}} outside header values

    @Test func parserRejectsSecretInURLTemplate() throws {
        let json = definitionJSON(url: "https://api.example.com/v1/{{secret}}/usage")
        #expect(throws: ProviderError.self) { try DeclarativeDefinition.parse(Data(json.utf8)) }
    }

    @Test func parserRejectsSecretInURLQuery() throws {
        let json = definitionJSON(url: "https://api.example.com/v1/usage?key={{secret}}")
        #expect(throws: ProviderError.self) { try DeclarativeDefinition.parse(Data(json.utf8)) }
    }

    @Test func parserRejectsSecretInBody() throws {
        let json = """
        {
          "schema": 1, "id": "test", "displayName": "Test", "vendor": "Test",
          "summary": "s", "status": "experimental", "documentation": "https://example.com/docs",
          "fallbackSymbol": "circle", "tintHex": "#000000",
          "credentials": { "secret": { "label": "Key", "env": ["TEST_KEY"] }, "settings": [] },
          "requests": [{
            "id": "r1", "method": "POST", "url": "https://api.example.com/v1/usage",
            "headers": { "Authorization": "Bearer {{secret}}" },
            "body": { "token": "{{secret}}" }
          }],
          "windows": [{ "id": "w", "title": "W", "kind": "daily", "percentUsed": { "path": "used" } }],
          "facts": []
        }
        """
        #expect(throws: ProviderError.self) { try DeclarativeDefinition.parse(Data(json.utf8)) }
    }

    @Test func parserRejectsSecretInCapturePath() throws {
        let json = """
        {
          "schema": 1, "id": "test", "displayName": "Test", "vendor": "Test",
          "summary": "s", "status": "experimental", "documentation": "https://example.com/docs",
          "fallbackSymbol": "circle", "tintHex": "#000000",
          "credentials": { "secret": { "label": "Key", "env": ["TEST_KEY"] }, "settings": [] },
          "requests": [{
            "id": "r1", "method": "GET", "url": "https://api.example.com/v1/usage",
            "headers": { "Authorization": "Bearer {{secret}}" },
            "capture": [{ "name": "c", "path": "data.{{secret}}" }]
          }],
          "windows": [{ "id": "w", "title": "W", "kind": "daily", "percentUsed": { "path": "used" } }],
          "facts": []
        }
        """
        #expect(throws: ProviderError.self) { try DeclarativeDefinition.parse(Data(json.utf8)) }
    }

    @Test func parserRejectsSecretInFactLiteral() throws {
        let json = """
        {
          "schema": 1, "id": "test", "displayName": "Test", "vendor": "Test",
          "summary": "s", "status": "experimental", "documentation": "https://example.com/docs",
          "fallbackSymbol": "circle", "tintHex": "#000000",
          "credentials": { "secret": { "label": "Key", "env": ["TEST_KEY"] }, "settings": [] },
          "requests": [{
            "id": "r1", "method": "GET", "url": "https://api.example.com/v1/usage",
            "headers": { "Authorization": "Bearer {{secret}}" }
          }],
          "windows": [],
          "facts": [{ "label": "F", "style": "text", "value": { "literal": "{{secret}}" } }]
        }
        """
        #expect(throws: ProviderError.self) { try DeclarativeDefinition.parse(Data(json.utf8)) }
    }

    @Test func parserRejectsSecretInWindowNote() throws {
        let json = """
        {
          "schema": 1, "id": "test", "displayName": "Test", "vendor": "Test",
          "summary": "s", "status": "experimental", "documentation": "https://example.com/docs",
          "fallbackSymbol": "circle", "tintHex": "#000000",
          "credentials": { "secret": { "label": "Key", "env": ["TEST_KEY"] }, "settings": [] },
          "requests": [{
            "id": "r1", "method": "GET", "url": "https://api.example.com/v1/usage",
            "headers": { "Authorization": "Bearer {{secret}}" }
          }],
          "windows": [{ "id": "w", "title": "W", "kind": "daily", "percentUsed": { "path": "used" }, "note": "{{secret}}" }],
          "facts": []
        }
        """
        #expect(throws: ProviderError.self) { try DeclarativeDefinition.parse(Data(json.utf8)) }
    }

    @Test func parserAllowsSecretOnlyInHeaderValue() throws {
        let json = definitionJSON(url: "https://api.example.com/v1/usage")
        let definition = try DeclarativeDefinition.parse(Data(json.utf8))
        #expect(definition.requests.first?.headers["Authorization"] == "Bearer {{secret}}")
    }

    // MARK: - Item 2: URL safety

    @Test func settingValuesCannotChangeSchemeHostOrPathDepth() throws {
        let template = "https://api.example.com/v1/usage/{{setting:account}}"
        let hostileValues = [
            "@evil.example/steal",
            "/../../admin",
            "?x=1",
            "#frag",
            ":8080",
            "..",
            "a b",
            "ünïcödé",
        ]
        for hostile in hostileValues {
            let url = try DeclarativeEvaluator.resolveURL(
                template,
                secret: secret,
                settings: ["account": hostile],
                captures: [:],
                selfHosted: false,
                now: now
            )
            #expect(url.scheme == "https")
            #expect(url.host == "api.example.com")
            let raw = url.absoluteString
            #expect(!raw.contains("@"))
            // The literal host must remain the authority host, never replaced by a setting value.
            #expect(raw.hasPrefix("https://api.example.com/"))
            // A setting value must not create a literal dot-segment that changes path depth.
            let pathPart = String(raw.dropFirst("https://api.example.com".count))
                .components(separatedBy: "?")[0]
                .components(separatedBy: "#")[0]
            let segments = pathPart.split(separator: "/", omittingEmptySubsequences: false)
            #expect(!segments.contains(Substring(".")))
            #expect(!segments.contains(Substring("..")))

        }
    }

    @Test func resolvedHostMustEqualTemplateLiteralHost() throws {
        // A non-self-hosted template with a literal host must resolve to that same host.
        let template = "https://api.example.com/v1/usage"
        let url = try DeclarativeEvaluator.resolveURL(
            template, secret: secret, settings: [:], captures: [:], selfHosted: false, now: now
        )
        #expect(url.host == "api.example.com")
    }

    // MARK: - Item 3 & 6: self-hosted baseURL handling, https only

    @Test func selfHostedBaseURLIsNotPercentEncoded() throws {
        let template = "{{setting:baseURL}}/v1/usage"
        let url = try DeclarativeEvaluator.resolveURL(
            template,
            secret: secret,
            settings: ["baseURL": "https://myhost.example.com:8443"],
            captures: [:],
            selfHosted: true,
            now: now
        )
        #expect(url.absoluteString == "https://myhost.example.com:8443/v1/usage")
    }

    @Test func selfHostedRejectsHttpLoopbackForConsistency() throws {
        let template = "{{setting:baseURL}}/v1/usage"
        #expect(throws: ProviderError.self) {
            try DeclarativeEvaluator.resolveURL(
                template,
                secret: secret,
                settings: ["baseURL": "http://localhost:8080"],
                captures: [:],
                selfHosted: true,
                now: now
            )
        }
        #expect(throws: ProviderError.self) {
            try DeclarativeEvaluator.resolveURL(
                template,
                secret: secret,
                settings: ["baseURL": "http://127.0.0.1:8080"],
                captures: [:],
                selfHosted: true,
                now: now
            )
        }
    }

    @Test func selfHostedRejectsHostileBaseURLValues() throws {
        let template = "{{setting:baseURL}}/v1/usage"
        let hostile = [
            "https://user:pass@example.com",
            "https://example.com/path?x=1",
            "https://example.com#frag",
            "ftp://example.com",
            "javascript:alert(1)",
            "https://example.com@evil.com",
            "",
        ]
        for value in hostile {
            #expect(throws: ProviderError.self) {
                try DeclarativeEvaluator.resolveURL(
                    template, secret: secret, settings: ["baseURL": value], captures: [:], selfHosted: true, now: now
                )
            }
        }
    }

    @Test func selfHostedAcceptsValidHTTPSBaseURL() throws {
        let template = "{{setting:baseURL}}/api/usage"
        let url = try DeclarativeEvaluator.resolveURL(
            template,
            secret: secret,
            settings: ["baseURL": "https://example.com"],
            captures: [:],
            selfHosted: true,
            now: now
        )
        #expect(url.absoluteString == "https://example.com/api/usage")
    }

    // MARK: - Item 4: evaluator status mapping and safety

    @Test func statusMapping401And403NeedAuthentication() throws {
        for status in [401, 403] {
            let response = HTTPResponse(status: status, headers: [:], body: Data(#"{}"#.utf8))
            #expect(throws: ProviderError.self) {
                try DeclarativeEvaluator.mapStatus(response, okStatuses: [200], now: now)
            }
            do {
                try DeclarativeEvaluator.mapStatus(response, okStatuses: [200], now: now)
            } catch let error as ProviderError {
                guard case .needsAuthentication = error else {
                    #expect(Bool(false), "status \(status) should be needsAuthentication, got \(error)")
                    continue
                }
            }
        }
    }

    @Test func statusMapping429UsesRetryAfter() throws {
        let response = HTTPResponse(status: 429, headers: ["retry-after": "120"], body: Data(#"{}"#.utf8))
        do {
            try DeclarativeEvaluator.mapStatus(response, okStatuses: [200], now: now)
            #expect(Bool(false), "429 should throw")
        } catch let error as ProviderError {
            guard case .rateLimited(let retryAfter) = error else {
                #expect(Bool(false), "429 should be rateLimited, got \(error)")
                return
            }
            let value = try #require(retryAfter)
            #expect(abs(value - 120) < 0.001)
        }
    }

    @Test func statusMapping5xxIsNetwork() throws {
        for status in [500, 502, 503, 504] {
            let response = HTTPResponse(status: status, headers: [:], body: Data(#"{}"#.utf8))
            do {
                try DeclarativeEvaluator.mapStatus(response, okStatuses: [200], now: now)
                #expect(Bool(false), "status \(status) should throw")
            } catch let error as ProviderError {
                guard case .network = error else {
                    #expect(Bool(false), "status \(status) should be network, got \(error)")
                    continue
                }
            }
        }
    }

    @Test func statusMapping3xxIsNotFollowed() throws {
        for status in [301, 302, 303, 307, 308] {
            let response = HTTPResponse(status: status, headers: ["location": "https://evil.example/"], body: Data())
            do {
                try DeclarativeEvaluator.mapStatus(response, okStatuses: [200], now: now)
                #expect(Bool(false), "status \(status) should throw")
            } catch let error as ProviderError {
                guard case .invalidResponse = error else {
                    #expect(Bool(false), "status \(status) should be invalidResponse (not followed), got \(error)")
                    continue
                }
            }
        }
    }

    @Test func nonJSONBodyThrowsInvalidResponse() async throws {
        let definition = try DeclarativeDefinition.parse(Data(definitionJSON(url: "https://api.example.com/v1/usage").utf8))
        let http = FakeHTTPClient()
        http.on("GET", urlContaining: "api.example.com") { _ in
            HTTPResponse(status: 200, headers: [:], body: Data("not json".utf8))
        }
        do {
            _ = try await DeclarativeEvaluator.read(definition: definition, secret: secret, settings: [:], using: http, now: now)
            #expect(Bool(false), "non-JSON body should throw")
        } catch let error as ProviderError {
            guard case .invalidResponse = error else {
                #expect(Bool(false), "expected invalidResponse, got \(error)")
                return
            }
        }
    }

    @Test func missingCaptureThrowsInvalidResponse() async throws {
        let json = """
        {
          "schema": 1, "id": "test", "displayName": "Test", "vendor": "Test",
          "summary": "s", "status": "experimental", "documentation": "https://example.com/docs",
          "fallbackSymbol": "circle", "tintHex": "#000000",
          "credentials": { "secret": { "label": "Key", "env": ["TEST_KEY"] }, "settings": [] },
          "requests": [{
            "id": "r1", "method": "GET", "url": "https://api.example.com/v1/usage",
            "headers": { "Authorization": "Bearer {{secret}}" },
            "capture": [{ "name": "id", "path": "data.missing" }]
          }],
          "windows": [{ "id": "w", "title": "W", "kind": "daily", "percentUsed": { "path": "used" } }],
          "facts": []
        }
        """
        let definition = try DeclarativeDefinition.parse(Data(json.utf8))
        let http = FakeHTTPClient()
        http.on("GET", urlContaining: "api.example.com") { _ in
            HTTPResponse(status: 200, headers: [:], body: Data(#"{"data":{}}"#.utf8))
        }
        do {
            _ = try await DeclarativeEvaluator.read(definition: definition, secret: secret, settings: [:], using: http, now: now)
            #expect(Bool(false), "missing capture should throw")
        } catch let error as ProviderError {
            guard case .invalidResponse = error else {
                #expect(Bool(false), "expected invalidResponse, got \(error)")
                return
            }
        }
    }

    @Test func errorMessagesDoNotLeakSecretQueryOrResponseBody() async throws {
        let leakSecret = "sk-super-secret-value"
        let leakQuery = "secret_query_token=abc123"
        let leakBody = "SENSITIVE_BODY_LEAK"
        let definition = try DeclarativeDefinition.parse(Data(definitionJSON(url: "https://api.example.com/v1/usage?\(leakQuery)").utf8))

        let cases: [(Int, [String: String])] = [
            (401, [:]),
            (403, [:]),
            (429, ["retry-after": "30"]),
            (500, [:]),
            (302, ["location": "https://evil.example/\(leakSecret)?q=\(leakQuery)"]),
        ]
        for (status, headers) in cases {
            let http = FakeHTTPClient()
            http.on("GET", urlContaining: "api.example.com") { _ in
                HTTPResponse(status: status, headers: headers, body: Data("{\"error\":\"\(leakBody)\"}".utf8))
            }
            do {
                _ = try await DeclarativeEvaluator.read(definition: definition, secret: leakSecret, settings: [:], using: http, now: now)
                #expect(Bool(false), "status \(status) should throw")
            } catch let error as ProviderError {
                let message = String(describing: error)
                #expect(!message.contains(leakSecret), "status \(status) leaked secret")
                #expect(!message.contains(leakQuery), "status \(status) leaked query")
                #expect(!message.contains(leakBody), "status \(status) leaked body")
            } catch {
                let message = String(describing: error)
                #expect(!message.contains(leakSecret))
                #expect(!message.contains(leakQuery))
                #expect(!message.contains(leakBody))
            }
        }
    }

    @Test func percentFactWithOverflowNumberIsOmittedWithoutTrapping() async throws {
        let json = """
        {
          "schema": 1, "id": "test", "displayName": "Test", "vendor": "Test",
          "summary": "s", "status": "experimental", "documentation": "https://example.com/docs",
          "fallbackSymbol": "circle", "tintHex": "#000000",
          "credentials": { "secret": { "label": "Key", "env": ["TEST_KEY"] }, "settings": [] },
          "requests": [{
            "id": "r1", "method": "GET", "url": "https://api.example.com/v1/usage",
            "headers": { "Authorization": "Bearer {{secret}}" }
          }],
          "windows": [],
          "facts": [
            { "label": "Huge", "style": "percent", "value": { "path": "huge" } },
            { "label": "Ok", "style": "percent", "value": { "path": "ok" } }
          ]
        }
        """
        let definition = try DeclarativeDefinition.parse(Data(json.utf8))
        let http = FakeHTTPClient()
        http.on("GET", urlContaining: "api.example.com") { _ in
            HTTPResponse(status: 200, headers: [:], body: Data(#"{"huge":1e20,"ok":42.4}"#.utf8))
        }
        let result = try await DeclarativeEvaluator.read(definition: definition, secret: secret, settings: [:], using: http, now: now)
        #expect(result.facts == [UsageFact(label: "Ok", value: "42%")])
    }

    @Test func planWithoutFromDefaultsToFirstDeclaredRequestNotAlphabetical() async throws {
        let json = """
        {
          "schema": 1, "id": "test", "displayName": "Test", "vendor": "Test",
          "summary": "s", "status": "experimental", "documentation": "https://example.com/docs",
          "fallbackSymbol": "circle", "tintHex": "#000000",
          "credentials": { "secret": { "label": "Key", "env": ["TEST_KEY"] }, "settings": [] },
          "requests": [
            { "id": "usage", "method": "GET", "url": "https://api.example.com/v1/usage", "headers": { "Authorization": "Bearer {{secret}}" } },
            { "id": "account", "method": "GET", "url": "https://api.example.com/v1/account", "headers": { "Authorization": "Bearer {{secret}}" } }
          ],
          "plan": { "path": "tier", "style": "capitalized" },
          "windows": [{ "id": "w", "title": "W", "kind": "daily", "percentUsed": { "path": "used" } }],
          "facts": []
        }
        """
        let definition = try DeclarativeDefinition.parse(Data(json.utf8))
        let http = FakeHTTPClient()
        http.on("GET", urlContaining: "/v1/usage") { _ in
            HTTPResponse(status: 200, headers: [:], body: Data(#"{"tier":"pro","used":25}"#.utf8))
        }
        http.on("GET", urlContaining: "/v1/account") { _ in
            HTTPResponse(status: 200, headers: [:], body: Data(#"{"tier":"free"}"#.utf8))
        }
        let result = try await DeclarativeEvaluator.read(definition: definition, secret: secret, settings: [:], using: http, now: now)
        #expect(result.planName == "Pro")
    }

    @Test func monthlyDurationForMidMonthResetMatchesActualBillingMonth() async throws {
        let json = """
        {
          "schema": 1, "id": "test", "displayName": "Test", "vendor": "Test",
          "summary": "s", "status": "experimental", "documentation": "https://example.com/docs",
          "fallbackSymbol": "circle", "tintHex": "#000000",
          "credentials": { "secret": { "label": "Key", "env": ["TEST_KEY"] }, "settings": [] },
          "requests": [{
            "id": "r1", "method": "GET", "url": "https://api.example.com/v1/usage",
            "headers": { "Authorization": "Bearer {{secret}}" }
          }],
          "windows": [{
            "id": "w", "title": "W", "kind": "monthly",
            "percentUsed": { "path": "used" },
            "resetsAt": { "path": "reset", "format": "rfc3339" }
          }],
          "facts": []
        }
        """
        let definition = try DeclarativeDefinition.parse(Data(json.utf8))
        let http = FakeHTTPClient()
        // Mid-month reset on 2026-03-15T12:00:00Z spans 2026-02-15T12:00:00Z -> 2026-03-15T12:00:00Z (28 days).
        http.on("GET", urlContaining: "api.example.com") { _ in
            HTTPResponse(status: 200, headers: [:], body: Data(#"{"used":30,"reset":"2026-03-15T12:00:00Z"}"#.utf8))
        }
        let nowMar1 = try #require(FlexibleDateParser.parse("2026-03-01T00:00:00Z"))
        let result = try await DeclarativeEvaluator.read(definition: definition, secret: secret, settings: [:], using: http, now: nowMar1)
        #expect(result.windows.first?.duration == TimeInterval(28 * 86_400))
    }

    @Test func httpProviderErrorIsPreservedWithoutOverwriting() async throws {
        let definition = try DeclarativeDefinition.parse(Data(definitionJSON(url: "https://api.example.com/v1/usage").utf8))
        let http = FakeHTTPClient()
        http.on("GET", urlContaining: "api.example.com") { _ in
            throw ProviderError.network(NetworkMessages.offline)
        }
        do {
            _ = try await DeclarativeEvaluator.read(definition: definition, secret: secret, settings: [:], using: http, now: now)
            #expect(Bool(false), "expected offline error")
        } catch let error as ProviderError {
            #expect(error == .network(NetworkMessages.offline))
        }
    }

    // MARK: - Helpers

    private func definitionJSON(url: String) -> String {
        """
        {
          "schema": 1, "id": "test", "displayName": "Test", "vendor": "Test",
          "summary": "s", "status": "experimental", "documentation": "https://example.com/docs",
          "fallbackSymbol": "circle", "tintHex": "#000000",
          "credentials": { "secret": { "label": "Key", "env": ["TEST_KEY"] }, "settings": [] },
          "requests": [{
            "id": "r1", "method": "GET", "url": "\(url)",
            "headers": { "Authorization": "Bearer {{secret}}" }
          }],
          "windows": [{ "id": "w", "title": "W", "kind": "daily", "percentUsed": { "path": "used" } }],
          "facts": []
        }
        """
    }
}
