import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Runs the checked-in synthetic definition against its offline conformance corpus.
@Suite struct SyntheticDeclarativeInterpreterTests {
    private let fixtureSecret = "synthetic-fixture-secret-do-not-log"

    @Test func allTenFixturesMatchTheirReadingsErrorsAndRequests() async throws {
        let root = Self.repositoryRoot
        let definition = try DeclarativeProviderDefinition.parse(
            Data(contentsOf: root.appendingPathComponent("providers/definitions/synthetic.json"))
        )
        let directory = root.appendingPathComponent("providers/conformance/synthetic", isDirectory: true)
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let expectedNames = [
            "at-limit.json", "auth-failure.json", "invalid.json", "no-renewal-time.json", "oddest.json",
            "over-limit.json", "rate-limited.json", "server-error.json", "typical.json", "zero-limit.json",
        ]
        #expect(fixtures.map(\.lastPathComponent) == expectedNames)

        for url in fixtures {
            let fixture = try SyntheticFixture.parse(Data(contentsOf: url), requestID: definition.request.id)
            let http = FakeHTTPClient()
            let response = fixture.response
            http.on("GET", urlContaining: definition.request.url.path) { _ in
                if response.transportError {
                    throw ProviderError.network("Synthetic fixture transport failure.")
                }
                return HTTPResponse(status: response.status, headers: response.headers, body: response.body)
            }

            let outcome = await Self.outcome(definition: definition, secret: fixtureSecret, http: http)
            switch fixture.expected {
            case .error(let name, let retryAfter):
                guard case .failure(let error) = outcome else {
                    #expect(Bool(false), "\(url.lastPathComponent) should return \(name)")
                    continue
                }
                #expect(Self.matches(error, name: name, retryAfter: retryAfter))
                #expect(!error.message.contains(fixtureSecret))
            case .reading(let plan, let windows, let facts):
                guard case .success(let reading) = outcome else {
                    #expect(Bool(false), "\(url.lastPathComponent) should produce a reading")
                    continue
                }
                try Self.assertReading(reading, plan: plan, windows: windows, facts: facts)
            }

            let requests = http.requests
            #expect(requests.count == 1)
            if let expected = fixture.expectedRequests {
                #expect(expected.count == requests.count)
                for (actual, expectedRequest) in zip(requests, expected) {
                    #expect(actual.body == nil)
                    #expect(Self.redactedRequest(actual, id: definition.request.id, secret: fixtureSecret) == expectedRequest)
                }
            }
        }
    }

    @Test func definitionRejectsUnknownKeysAndUnsupportedSyntax() throws {
        let url = Self.repositoryRoot.appendingPathComponent("providers/definitions/synthetic.json")
        let original = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        let variants = [
            original.replacingOccurrences(of: "\"schema\": 1,", with: "\"schema\": 1,\n  \"futureKey\": true,"),
            original.replacingOccurrences(of: "\"fallbackSymbol\": \"square.stack.3d.up\"", with: "\"fallbackSymbol\": \"not-a-symbol\""),
            original.replacingOccurrences(
                of: "\"url\": \"https://api.synthetic.new/v2/quotas\",",
                with: "\"url\": \"https://api.synthetic.new/v2/quotas\",\n      \"okStatuses\": [200],"
            ),
            original.replacingOccurrences(
                of: "\"path\": \"subscription.requests\"",
                with: "\"path\": \"subscription.requests\", \"aggregate\": \"sum\""
            ),
        ]
        for variant in variants {
            let parsed: DeclarativeProviderDefinition?
            do {
                parsed = try DeclarativeProviderDefinition.parse(Data(variant.utf8))
            } catch is ProviderError {
                parsed = nil
            }
            #expect(parsed == nil)
        }
    }

    @Test func definitionRejectsNonSyntheticIDsAndMalformedNotePlaceholders() throws {
        let url = Self.repositoryRoot.appendingPathComponent("providers/definitions/synthetic.json")
        let original = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        let variants = [
            original.replacingOccurrences(of: "\"id\": \"synthetic\"", with: "\"id\": \"another-provider\""),
            original.replacingOccurrences(
                of: "\"note\": \"{{remaining}} of {{limit}} left\"",
                with: "\"note\": \"stray}} {{remaining}} of {{limit}} left\""
            ),
        ]
        for variant in variants {
            let parsed: DeclarativeProviderDefinition?
            do {
                parsed = try DeclarativeProviderDefinition.parse(Data(variant.utf8))
            } catch is ProviderError {
                parsed = nil
            }
            #expect(parsed == nil)
        }
    }

    @Test func compactNotesUseThreeSignificantDigitsAndCarryUnits() {
        #expect(DeclarativeInterpreter.compact(0.12345) == "0.123")
        #expect(DeclarativeInterpreter.compact(999.9) == "1k")
        #expect(DeclarativeInterpreter.compact(1_000) == "1k")
        #expect(DeclarativeInterpreter.compact(1_015) == "1.02k")
        #expect(DeclarativeInterpreter.compact(999_999) == "1M")
    }

    @Test func fixtureParserRejectsUnknownKeys() throws {
        let url = Self.repositoryRoot.appendingPathComponent("providers/conformance/synthetic/typical.json")
        let original = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        let changed = original.replacingOccurrences(
            of: "\"description\": \"27 of 135 used: 108 left, a fraction of 0.2; the renewal time is shown as reported.\",",
            with: "\"description\": \"27 of 135 used: 108 left, a fraction of 0.2; the renewal time is shown as reported.\",\n  \"futureKey\": true,"
        )
        #expect(throws: ProviderError.self) {
            try SyntheticFixture.parse(Data(changed.utf8), requestID: "quotas")
        }
    }

    @Test func fixtureParserRejectsStatusesOutsideSchemaRange() throws {
        let url = Self.repositoryRoot.appendingPathComponent("providers/conformance/synthetic/typical.json")
        let original = String(decoding: try Data(contentsOf: url), as: UTF8.self)

        for status in [99, 600] {
            let mutation = original.replacingOccurrences(
                of: #""status": 200"#,
                with: "\"status\": \(status)"
            )
            #expect(mutation != original)
            #expect(throws: ProviderError.self) {
                try SyntheticFixture.parse(Data(mutation.utf8), requestID: "quotas")
            }
        }
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../", isDirectory: true).standardizedFileURL
    }

    private static func outcome(
        definition: DeclarativeProviderDefinition,
        secret: String,
        http: FakeHTTPClient
    ) async -> Result<DeclarativeReading, ProviderError> {
        do {
            return .success(try await DeclarativeInterpreter.read(definition: definition, secret: secret, using: http))
        } catch let error as ProviderError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.network("Unexpected cancellation in offline fixture."))
        } catch {
            return .failure(.network("Unexpected failure in offline fixture."))
        }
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

    private static func assertReading(
        _ actual: DeclarativeReading,
        plan: JSONValue?,
        windows: [FixtureWindow]?,
        facts: [FixtureFact]?
    ) throws {
        if let plan {
            switch plan {
            case .null:
                #expect(actual.planName == nil)
            case .string(let value):
                #expect(actual.planName == value)
            default:
                throw SyntheticFixture.invalidFixture
            }
        }
        if let windows {
            #expect(actual.windows.count == windows.count)
            for (window, expected) in zip(actual.windows, windows) {
                #expect(window.id == expected.id)
                #expect(window.title == expected.title)
                #expect(window.kind == expected.kind)
                #expect(abs(window.usedFraction - expected.usedFraction) <= 0.0000000005)
                #expect(window.resetsAt == expected.resetsAt)
                #expect(window.durationSeconds == expected.durationSeconds)
                #expect(window.note == expected.note)
            }
        }
        if let facts {
            #expect(actual.facts.count == facts.count)
            for (fact, expected) in zip(actual.facts, facts) {
                #expect(fact.label == expected.label)
                #expect(fact.value == expected.value)
            }
        }
    }

    /// Builds only the conformance fields after redacting the synthetic token.
    private static func redactedRequest(_ request: HTTPRequest, id: String, secret: String) -> JSONValue {
        let headers = request.headers.mapValues { $0.replacingOccurrences(of: secret, with: "<secret>") }
        var fields: [String: JSONValue] = [
            "id": .string(id),
            "method": .string(request.method),
            "url": .string(request.url.absoluteString),
            "headers": .object(headers.mapValues(JSONValue.string)),
        ]
        if request.body != nil { fields["body"] = .string("<unsupported>") }
        return .object(fields)
    }
}

private struct FixtureWindow {
    var id: String
    var title: String
    var kind: String?
    var usedFraction: Double
    var resetsAt: Date?
    var durationSeconds: Double?
    var note: String?
}

private struct FixtureFact {
    var label: String
    var value: String
}

private struct SyntheticFixture {
    struct Response: Sendable {
        var transportError: Bool
        var status: Int
        var headers: [String: String]
        var body: Data
    }

    enum Expected {
        case error(String, retryAfter: Double?)
        case reading(plan: JSONValue?, windows: [FixtureWindow]?, facts: [FixtureFact]?)
    }

    var response: Response
    var expected: Expected
    var expectedRequests: [JSONValue]?

    static func parse(_ data: Data, requestID: String) throws -> SyntheticFixture {
        let root: JSONValue
        do { root = try JSONValue.parse(data) } catch { throw invalidFixture }
        let object = try fields(
            root,
            required: ["description", "now", "settings", "responses", "expect"],
            optional: ["expectRequests"]
        )
        _ = try text(object["description"])
        let now = try text(object["now"])
        guard now.hasSuffix("Z"), ISO8601DateFormatter().date(from: now) != nil, emptyObject(object["settings"]) else {
            throw invalidFixture
        }

        let responses = try fields(object["responses"], required: [requestID])
        let responseObject = try objectValue(responses[requestID])
        let expected = try parseExpected(object["expect"])
        let expectedRequests = try parseExpectedRequests(object["expectRequests"])
        if Set(responseObject.keys) == ["transportError"] {
            guard responseObject["transportError"]?.boolValue == true else { throw invalidFixture }
            return SyntheticFixture(
                response: Response(transportError: true, status: 0, headers: [:], body: Data()),
                expected: expected,
                expectedRequests: expectedRequests
            )
        }

        let fields = try fields(
            .object(responseObject),
            required: ["status"],
            optional: ["headers", "body", "bodyText"]
        )
        guard (fields["body"] == nil) != (fields["bodyText"] == nil),
              let status = integer(fields["status"]), (100...599).contains(status) else {
            throw invalidFixture
        }
        let headers: [String: String]
        if let value = fields["headers"] {
            headers = try stringObject(value).reduce(into: [:]) { $0[$1.key.lowercased()] = $1.value }
        } else {
            headers = [:]
        }
        let body: Data
        if let value = fields["body"] {
            body = try jsonData(value)
        } else if let value = fields["bodyText"]?.stringValue {
            body = Data(value.utf8)
        } else {
            throw invalidFixture
        }
        return SyntheticFixture(
            response: Response(transportError: false, status: status, headers: headers, body: body),
            expected: expected,
            expectedRequests: expectedRequests
        )
    }

    private static func parseExpected(_ value: JSONValue?) throws -> Expected {
        let object = try objectValue(value)
        if let error = object["error"] {
            let fields = try fields(.object(object), required: ["error"], optional: ["retryAfterSeconds"])
            guard let name = error.stringValue,
                  ["needsAuthentication", "rateLimited", "network", "unavailable", "invalidResponse"].contains(name) else {
                throw invalidFixture
            }
            let retry = try fields["retryAfterSeconds"].map(number)
            guard retry == nil || name == "rateLimited" else { throw invalidFixture }
            return .error(name, retryAfter: retry)
        }
        let fields = try fields(.object(object), required: [], optional: ["plan", "windows", "facts"])
        guard !fields.isEmpty else { throw invalidFixture }
        let windows = try fields["windows"].map { try array($0).map(parseWindow) }
        let facts = try fields["facts"].map { try array($0).map(parseFact) }
        return .reading(plan: fields["plan"], windows: windows, facts: facts)
    }

    private static func parseWindow(_ value: JSONValue) throws -> FixtureWindow {
        let object = try fields(
            value,
            required: ["id", "title", "kind", "usedFraction", "resetsAt", "durationSeconds", "note"]
        )
        let kind = try nullableText(object["kind"])
        let resetsAt = try nullableText(object["resetsAt"]).map(utcDate)
        let duration = try nullableNumber(object["durationSeconds"])
        let note = try nullableText(object["note"])
        return FixtureWindow(
            id: try text(object["id"]),
            title: try text(object["title"]),
            kind: kind,
            usedFraction: try number(object["usedFraction"]),
            resetsAt: resetsAt,
            durationSeconds: duration,
            note: note
        )
    }

    private static func parseFact(_ value: JSONValue) throws -> FixtureFact {
        let object = try fields(value, required: ["label", "value"])
        return FixtureFact(label: try text(object["label"]), value: try text(object["value"]))
    }

    private static func parseExpectedRequests(_ value: JSONValue?) throws -> [JSONValue]? {
        guard let value else { return nil }
        return try array(value).map { request in
            let object = try fields(request, required: ["id", "method", "url", "headers"])
            guard Set(object.keys) == ["id", "method", "url", "headers"] else { throw invalidFixture }
            _ = try text(object["id"])
            _ = try text(object["method"])
            _ = try text(object["url"])
            _ = try stringObject(object["headers"]!)
            return request
        }
    }

    private static func fields(
        _ value: JSONValue?,
        required: Set<String>,
        optional: Set<String> = []
    ) throws -> [String: JSONValue] {
        guard let object = value?.objectValue else { throw invalidFixture }
        let keys = Set(object.keys)
        guard required.isSubset(of: keys), keys.isSubset(of: required.union(optional)) else { throw invalidFixture }
        return object
    }

    private static func objectValue(_ value: JSONValue?) throws -> [String: JSONValue] {
        guard let object = value?.objectValue else { throw invalidFixture }
        return object
    }

    private static func array(_ value: JSONValue) throws -> [JSONValue] {
        guard let values = value.arrayValue else { throw invalidFixture }
        return values
    }

    private static func text(_ value: JSONValue?) throws -> String {
        guard let value = value?.stringValue,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw invalidFixture }
        return value
    }

    private static func nullableText(_ value: JSONValue?) throws -> String? {
        guard let value else { throw invalidFixture }
        if case .null = value { return nil }
        return try text(value)
    }

    private static func integer(_ value: JSONValue?) -> Int? {
        guard case .number(let number)? = value, number.isFinite,
              number.rounded(.towardZero) == number, number >= Double(Int.min), number < Double(Int.max) else {
            return nil
        }
        return Int(number)
    }

    private static func number(_ value: JSONValue?) throws -> Double {
        guard case .number(let number)? = value, number.isFinite else { throw invalidFixture }
        return number
    }

    private static func nullableNumber(_ value: JSONValue?) throws -> Double? {
        guard let value else { throw invalidFixture }
        if case .null = value { return nil }
        return try number(value)
    }

    private static func stringObject(_ value: JSONValue) throws -> [String: String] {
        guard let object = value.objectValue else { throw invalidFixture }
        return try object.reduce(into: [:]) { result, pair in
            result[pair.key] = try text(pair.value)
        }
    }

    private static func emptyObject(_ value: JSONValue?) -> Bool {
        guard let object = value?.objectValue else { return false }
        return object.isEmpty
    }

    private static func utcDate(_ value: String) throws -> Date {
        guard value.hasSuffix("Z"), let date = ISO8601DateFormatter().date(from: value) else { throw invalidFixture }
        return date
    }

    private static func jsonData(_ value: JSONValue) throws -> Data {
        func bridge(_ value: JSONValue) -> Any {
            switch value {
            case .null: NSNull()
            case .bool(let flag): NSNumber(value: flag)
            case .number(let number): NSNumber(value: number)
            case .string(let text): text
            case .array(let values): values.map(bridge)
            case .object(let members): members.mapValues(bridge)
            }
        }
        do {
            return try JSONSerialization.data(withJSONObject: bridge(value), options: [.fragmentsAllowed, .sortedKeys])
        } catch {
            throw invalidFixture
        }
    }

    static var invalidFixture: ProviderError {
        .invalidResponse("The synthetic conformance fixture is invalid.")
    }
}
