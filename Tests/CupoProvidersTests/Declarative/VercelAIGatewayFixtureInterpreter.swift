import Foundation
import CupoCore

/// Offline-only evaluator for the checked-in Vercel AI Gateway credits definition and fixtures.
/// This file belongs to the test target and never reads credentials or contacts the service.
struct VercelAIGatewayDefinition: Sendable, Equatable {
    struct Fact: Sendable, Equatable {
        var label: String
        var path: String
    }

    struct Request: Sendable, Equatable {
        var id: String
        var url: URL
    }

    var request: Request
    var facts: [Fact]

    static func parse(_ data: Data) throws -> VercelAIGatewayDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw VercelAIGatewayFixtureError.invalidDefinition
        }

        do {
        let object = try VercelAIGatewayStrict.object(
            root,
            required: [
                "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                "fallbackSymbol", "tintHex", "usagePageURL", "credentials", "requests", "windows", "facts",
            ]
        )
        guard VercelAIGatewayStrict.integer(object["schema"]) == 1,
              try VercelAIGatewayStrict.text(object["id"]) == "vercel-ai-gateway",
              try VercelAIGatewayStrict.text(object["displayName"]) == "Vercel AI Gateway",
              try VercelAIGatewayStrict.text(object["vendor"]) == "Vercel",
              try VercelAIGatewayStrict.text(object["summary"])
                == "AI Gateway Credits left on the team, and the credits used to date.",
              try VercelAIGatewayStrict.text(object["status"]) == "experimental",
              try VercelAIGatewayStrict.text(object["documentation"])
                == "https://vercel.com/docs/ai-gateway/sdks-and-apis/rest-api",
              try VercelAIGatewayStrict.text(object["fallbackSymbol"]) == "triangle",
              try VercelAIGatewayStrict.text(object["tintHex"]) == "#111111",
              try VercelAIGatewayStrict.text(object["usagePageURL"]) == "https://vercel.com/dashboard" else {
            throw VercelAIGatewayFixtureError.invalidDefinition
        }

        let credentials = try VercelAIGatewayStrict.object(object["credentials"], required: ["secret", "settings"])
        let secret = try VercelAIGatewayStrict.object(
            credentials["secret"],
            required: ["label", "env", "help"]
        )
        guard try VercelAIGatewayStrict.text(secret["label"]) == "AI Gateway API key",
              try VercelAIGatewayStrict.stringArray(secret["env"]) == ["AI_GATEWAY_API_KEY"],
              try VercelAIGatewayStrict.text(secret["help"])
                == "The team is inferred from this AI Gateway API key.",
              try VercelAIGatewayStrict.emptyArray(credentials["settings"]),
              try VercelAIGatewayStrict.emptyArray(object["windows"]) else {
            throw VercelAIGatewayFixtureError.invalidDefinition
        }

        let requests = try VercelAIGatewayStrict.array(object["requests"])
        guard requests.count == 1 else { throw VercelAIGatewayFixtureError.invalidDefinition }
        let requestFields = try VercelAIGatewayStrict.object(
            requests[0],
            required: ["id", "method", "url", "headers"]
        )
        let endpoint = "https://ai-gateway.vercel.sh/v1/credits"
        guard try VercelAIGatewayStrict.text(requestFields["id"]) == "credits",
              try VercelAIGatewayStrict.text(requestFields["method"]) == "GET",
              try VercelAIGatewayStrict.text(requestFields["url"]) == endpoint,
              let headerValue = requestFields["headers"],
              try VercelAIGatewayStrict.stringObject(headerValue) == [
                "Authorization": "Bearer {{secret}}",
              ],
              let url = URL(string: endpoint) else {
            throw VercelAIGatewayFixtureError.invalidDefinition
        }

        let facts = try VercelAIGatewayStrict.array(object["facts"]).map { value -> Fact in
            let fields = try VercelAIGatewayStrict.object(value, required: ["label", "value", "style", "currency"])
            let source = try VercelAIGatewayStrict.object(fields["value"], required: ["path"])
            guard try VercelAIGatewayStrict.text(fields["style"]) == "currency",
                  try VercelAIGatewayStrict.text(fields["currency"]) == "USD" else {
                throw VercelAIGatewayFixtureError.invalidDefinition
            }
            return Fact(
                label: try VercelAIGatewayStrict.text(fields["label"]),
                path: try VercelAIGatewayStrict.text(source["path"])
            )
        }
        let supportedFacts = [
            Fact(label: "Credits left", path: "balance"),
            Fact(label: "Credits used to date", path: "total_used"),
        ]
        guard facts == supportedFacts else { throw VercelAIGatewayFixtureError.invalidDefinition }

        return VercelAIGatewayDefinition(request: Request(id: "credits", url: url), facts: facts)
        } catch {
            throw VercelAIGatewayFixtureError.invalidDefinition
        }
    }
}

struct VercelAIGatewayFactReading: Sendable, Equatable {
    var label: String
    var value: String
}

struct VercelAIGatewayReading: Sendable, Equatable {
    var facts: [VercelAIGatewayFactReading]
}

enum VercelAIGatewayInterpreter {
    static func read(
        definition: VercelAIGatewayDefinition,
        secret: String,
        using http: any HTTPClient
    ) async throws -> VercelAIGatewayReading {
        guard !secret.isEmpty else {
            throw ProviderError.needsAuthentication("Check the AI Gateway API key.")
        }

        let request = HTTPRequest(
            method: "GET",
            url: definition.request.url,
            headers: ["Authorization": "Bearer \(secret)"]
        )
        let response: HTTPResponse
        do {
            response = try await http.send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ProviderError.network(NetworkMessages.connectionFailed)
        }

        switch response.status {
        case 401, 403:
            throw ProviderError.needsAuthentication("Check the AI Gateway API key.")
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter)
        case 500..<600:
            throw ProviderError.network(NetworkMessages.connectionFailed)
        case 200:
            break
        default:
            throw ProviderError.unavailable("Vercel AI Gateway credits are unavailable.")
        }

        let payload: JSONValue
        do {
            payload = try JSONValue.parse(response.body)
        } catch {
            throw VercelAIGatewayFixtureError.invalidResponse
        }

        let facts = definition.facts.compactMap { fact -> VercelAIGatewayFactReading? in
            guard let raw = Self.value(at: fact.path, in: payload),
                  let rendered = Self.renderUSD(raw) else {
                return nil
            }
            return VercelAIGatewayFactReading(label: fact.label, value: rendered)
        }
        guard !facts.isEmpty else { throw VercelAIGatewayFixtureError.invalidResponse }
        return VercelAIGatewayReading(facts: facts)
    }

    static func renderUSD(_ value: JSONValue) -> String? {
        let amount: Double
        switch value {
        case .number(let number):
            amount = number
        case .string(let string):
            guard string.range(
                of: #"^[+-]?[0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$"#,
                options: .regularExpression
            ) != nil,
            let number = Double(string) else {
                return nil
            }
            amount = number
        default:
            return nil
        }
        guard amount.isFinite else { return nil }

        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.maximumIntegerDigits = 340
        formatter.roundingMode = .halfEven
        let sign = amount < 0 ? "-" : ""
        return formatter.string(from: NSNumber(value: abs(amount))).map { "\(sign)$\($0)" }
    }

    private static func value(at path: String, in root: JSONValue) -> JSONValue? {
        var current = root
        for component in path.split(separator: ".", omittingEmptySubsequences: false) {
            guard let members = current.objectValue,
                  let next = members[String(component)],
                  !next.isNull else {
                return nil
            }
            current = next
        }
        return current
    }
}

struct VercelAIGatewayFixture {
    struct Response {
        var status: Int
        var headers: [String: String]
        var body: Data
        var transportError = false
    }

    struct ExpectedRequest: Equatable {
        var id: String
        var method: String
        var url: String
        var headers: [String: String]
    }

    enum Expected {
        case error(name: String, retryAfterSeconds: Double?)
        case reading(facts: [VercelAIGatewayFactReading])
    }

    var response: Response
    var expected: Expected
    var expectedRequests: [ExpectedRequest]?

    static func parse(_ data: Data) throws -> VercelAIGatewayFixture {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw VercelAIGatewayFixtureError.invalidFixture
        }
        let fields = try VercelAIGatewayStrict.object(
            root,
            required: ["description", "now", "settings", "responses", "expect"],
            optional: ["expectRequests"]
        )
        _ = try VercelAIGatewayStrict.text(fields["description"])
        guard isTimestamp(try VercelAIGatewayStrict.text(fields["now"])),
              try VercelAIGatewayStrict.emptyObject(fields["settings"]) else {
            throw VercelAIGatewayFixtureError.invalidFixture
        }
        guard let responses = fields["responses"]?.objectValue,
              responses.count == 1,
              let responseValue = responses["credits"] else {
            throw VercelAIGatewayFixtureError.invalidFixture
        }

        let responseFields = try VercelAIGatewayStrict.object(
            responseValue,
            required: [],
            optional: ["status", "headers", "body", "bodyText", "transportError"]
        )
        let response: Response
        if let transportError = responseFields["transportError"] {
            guard VercelAIGatewayStrict.boolean(transportError) == true,
                  Set(responseFields.keys) == ["transportError"] else {
                throw VercelAIGatewayFixtureError.invalidFixture
            }
            response = Response(status: 0, headers: [:], body: Data(), transportError: true)
        } else {
            guard (responseFields["body"] != nil) != (responseFields["bodyText"] != nil),
                  let status = VercelAIGatewayStrict.integer(responseFields["status"]),
                  (100...599).contains(status) else {
                throw VercelAIGatewayFixtureError.invalidFixture
            }
            let originalHeaders = try responseFields["headers"].map {
                try VercelAIGatewayStrict.stringObject($0)
            } ?? [:]
            var headers: [String: String] = [:]
            for (key, value) in originalHeaders {
                let normalized = key.lowercased()
                guard headers[normalized] == nil else { throw VercelAIGatewayFixtureError.invalidFixture }
                headers[normalized] = value
            }

            let body: Data
            if let value = responseFields["body"] {
                body = try VercelAIGatewayStrict.jsonData(value)
            } else if let text = responseFields["bodyText"]?.stringValue {
                body = Data(text.utf8)
            } else {
                throw VercelAIGatewayFixtureError.invalidFixture
            }
            response = Response(status: status, headers: headers, body: body)
        }

        return VercelAIGatewayFixture(
            response: response,
            expected: try parseExpected(fields["expect"]),
            expectedRequests: try parseExpectedRequests(fields["expectRequests"])
        )
    }

    private static func parseExpected(_ value: JSONValue?) throws -> Expected {
        guard let members = value?.objectValue else { throw VercelAIGatewayFixtureError.invalidFixture }
        if let errorValue = members["error"] {
            let fields = try VercelAIGatewayStrict.object(
                .object(members),
                required: ["error"],
                optional: ["retryAfterSeconds"]
            )
            let name = try VercelAIGatewayStrict.text(errorValue)
            guard ["needsAuthentication", "network", "invalidResponse", "rateLimited", "unavailable"].contains(name) else {
                throw VercelAIGatewayFixtureError.invalidFixture
            }
            let retryAfter = fields["retryAfterSeconds"].flatMap(VercelAIGatewayStrict.number)
            guard fields["retryAfterSeconds"] == nil || (
                retryAfter.map { $0 >= 0 && $0 <= HTTPResponse.maximumRetryAfter } == true
                    && name == "rateLimited"
            ) else {
                throw VercelAIGatewayFixtureError.invalidFixture
            }
            return .error(name: name, retryAfterSeconds: retryAfter)
        }

        let fields = try VercelAIGatewayStrict.object(.object(members), required: ["windows", "facts"])
        guard try VercelAIGatewayStrict.emptyArray(fields["windows"]) else {
            throw VercelAIGatewayFixtureError.invalidFixture
        }
        let facts = try VercelAIGatewayStrict.array(fields["facts"]).map { value in
            let fields = try VercelAIGatewayStrict.object(value, required: ["label", "value"])
            return VercelAIGatewayFactReading(
                label: try VercelAIGatewayStrict.text(fields["label"]),
                value: try VercelAIGatewayStrict.text(fields["value"])
            )
        }
        guard !facts.isEmpty else { throw VercelAIGatewayFixtureError.invalidFixture }
        return .reading(facts: facts)
    }

    private static func parseExpectedRequests(_ value: JSONValue?) throws -> [ExpectedRequest]? {
        guard let value else { return nil }
        return try VercelAIGatewayStrict.array(value).map { value in
            let fields = try VercelAIGatewayStrict.object(value, required: ["id", "method", "url", "headers"])
            guard let headers = fields["headers"] else {
                throw VercelAIGatewayFixtureError.invalidFixture
            }
            return ExpectedRequest(
                id: try VercelAIGatewayStrict.text(fields["id"]),
                method: try VercelAIGatewayStrict.text(fields["method"]),
                url: try VercelAIGatewayStrict.text(fields["url"]),
                headers: try VercelAIGatewayStrict.stringObject(headers)
            )
        }
    }

    private static func isTimestamp(_ value: String) -> Bool {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if formatter.date(from: value) != nil { return true }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value) != nil
    }
}

private enum VercelAIGatewayFixtureError {
    static let invalidDefinition = ProviderError.invalidResponse(
        "The Vercel AI Gateway fixture definition is invalid or uses unsupported syntax."
    )
    static let invalidFixture = ProviderError.invalidResponse(
        "The Vercel AI Gateway conformance fixture is invalid or uses unsupported syntax."
    )
    static let invalidResponse = ProviderError.invalidResponse("The provider sent a response Cupo could not read.")
}

private enum VercelAIGatewayStrict {
    static func object(
        _ value: JSONValue?,
        required: [String],
        optional: [String] = []
    ) throws -> [String: JSONValue] {
        guard let members = value?.objectValue else { throw VercelAIGatewayFixtureError.invalidFixture }
        let keys = Set(members.keys)
        guard Set(required).isSubset(of: keys), keys.isSubset(of: Set(required).union(optional)) else {
            throw VercelAIGatewayFixtureError.invalidFixture
        }
        return members
    }

    static func text(_ value: JSONValue?) throws -> String {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw VercelAIGatewayFixtureError.invalidFixture
        }
        return text
    }

    static func integer(_ value: JSONValue?) -> Int? {
        guard case .number(let number)? = value,
              number.isFinite,
              number == number.rounded(.towardZero),
              number >= -9_223_372_036_854_775_808.0,
              number < 9_223_372_036_854_775_808.0 else { return nil }
        return Int(number)
    }

    static func number(_ value: JSONValue?) -> Double? {
        guard case .number(let number)? = value, number.isFinite else { return nil }
        return number
    }

    static func boolean(_ value: JSONValue) -> Bool? {
        guard case .bool(let value) = value else { return nil }
        return value
    }

    static func array(_ value: JSONValue?) throws -> [JSONValue] {
        guard let values = value?.arrayValue else { throw VercelAIGatewayFixtureError.invalidFixture }
        return values
    }

    static func emptyArray(_ value: JSONValue?) throws -> Bool {
        try array(value).isEmpty
    }

    static func emptyObject(_ value: JSONValue?) throws -> Bool {
        guard let object = value?.objectValue else { throw VercelAIGatewayFixtureError.invalidFixture }
        return object.isEmpty
    }

    static func stringArray(_ value: JSONValue?) throws -> [String] {
        try array(value).map { try text($0) }
    }

    static func stringObject(_ value: JSONValue) throws -> [String: String] {
        guard let members = value.objectValue else { throw VercelAIGatewayFixtureError.invalidFixture }
        var result: [String: String] = [:]
        for (key, value) in members {
            guard !key.isEmpty, result[key] == nil else { throw VercelAIGatewayFixtureError.invalidFixture }
            result[key] = try text(value)
        }
        return result
    }

    static func jsonData(_ value: JSONValue) throws -> Data {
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
            throw VercelAIGatewayFixtureError.invalidFixture
        }
    }
}
