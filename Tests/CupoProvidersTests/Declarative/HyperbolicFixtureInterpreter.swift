import Foundation
import CupoCore

/// Offline-only evaluator for the checked-in Hyperbolic balance definition and fixtures.
/// This type stays in the test target and accepts only a caller-supplied secret and HTTP client.
struct HyperbolicDefinition: Sendable, Equatable {
    struct Request: Sendable, Equatable {
        var id: String
        var url: URL
        var headers: [String: String]
    }

    struct Fact: Sendable, Equatable {
        var label: String
        var path: String
        var scale: Double
    }

    var request: Request
    var fact: Fact

    static func parse(_ data: Data) throws -> HyperbolicDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw HyperbolicFixtureError.invalidDefinition
        }

        do {
            let object = try HyperbolicStrict.object(
                root,
                required: [
                    "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                    "fallbackSymbol", "tintHex", "credentials", "requests", "windows", "facts",
                ]
            )
            let endpoint = "https://api.hyperbolic.ai/v2/customer/balance"
            guard HyperbolicStrict.integer(object["schema"]) == 1,
                  try HyperbolicStrict.text(object["id"]) == "hyperbolic",
                  try HyperbolicStrict.text(object["displayName"]) == "Hyperbolic credit balance",
                  try HyperbolicStrict.text(object["vendor"]) == "Hyperbolic",
                  try HyperbolicStrict.text(object["summary"])
                    == "Credit balance of a Hyperbolic account, in dollars: the vendor states that one credit is one dollar.",
                  try HyperbolicStrict.text(object["status"]) == "experimental",
                  try HyperbolicStrict.text(object["documentation"])
                    == "https://hyperbolic.ai/docs/api-reference/balances/get-the-current-user-or-organization-accounts-balance.md",
                  try HyperbolicStrict.text(object["fallbackSymbol"]) == "creditcard",
                  try HyperbolicStrict.text(object["tintHex"]) == "#0EA5E9",
                  let url = URL(string: endpoint) else {
                throw HyperbolicFixtureError.invalidDefinition
            }

            let credentials = try HyperbolicStrict.object(object["credentials"], required: ["secret", "settings"])
            let secret = try HyperbolicStrict.object(
                credentials["secret"],
                required: ["label", "env", "help"]
            )
            guard try HyperbolicStrict.text(secret["label"]) == "API key",
                  try HyperbolicStrict.stringArray(secret["env"]) == ["HYPERBOLIC_API_KEY"],
                  try HyperbolicStrict.text(secret["help"])
                    == "A Bearer API key of the Hyperbolic account whose balance is read.",
                  try HyperbolicStrict.emptyArray(credentials["settings"]),
                  try HyperbolicStrict.emptyArray(object["windows"]) else {
                throw HyperbolicFixtureError.invalidDefinition
            }

            let requests = try HyperbolicStrict.array(object["requests"])
            guard requests.count == 1 else { throw HyperbolicFixtureError.invalidDefinition }
            let requestFields = try HyperbolicStrict.object(
                requests[0],
                required: ["id", "method", "url", "headers"]
            )
            let requestHeaders = try HyperbolicStrict.stringObject(requestFields["headers"])
            guard try HyperbolicStrict.text(requestFields["id"]) == "balance",
                  try HyperbolicStrict.text(requestFields["method"]) == "GET",
                  try HyperbolicStrict.text(requestFields["url"]) == endpoint,
                  requestHeaders == ["Authorization": "Bearer {{secret}}"] else {
                throw HyperbolicFixtureError.invalidDefinition
            }

            let facts = try HyperbolicStrict.array(object["facts"])
            guard facts.count == 1 else { throw HyperbolicFixtureError.invalidDefinition }
            let factFields = try HyperbolicStrict.object(
                facts[0],
                required: ["label", "value", "style", "currency"]
            )
            let source = try HyperbolicStrict.object(factFields["value"], required: ["path", "scale"])
            let fact = Fact(
                label: try HyperbolicStrict.text(factFields["label"]),
                path: try HyperbolicStrict.text(source["path"]),
                scale: try HyperbolicStrict.number(source["scale"])
            )
            guard fact == Fact(label: "Credit balance", path: "balanceCents", scale: 0.01),
                  try HyperbolicStrict.text(factFields["style"]) == "currency",
                  try HyperbolicStrict.text(factFields["currency"]) == "USD" else {
                throw HyperbolicFixtureError.invalidDefinition
            }

            return HyperbolicDefinition(
                request: Request(id: "balance", url: url, headers: requestHeaders),
                fact: fact
            )
        } catch {
            throw HyperbolicFixtureError.invalidDefinition
        }
    }
}

struct HyperbolicFactReading: Sendable, Equatable {
    var label: String
    var value: String
}

struct HyperbolicReading: Sendable, Equatable {
    var facts: [HyperbolicFactReading]
}

enum HyperbolicFixtureInterpreter {
    static func read(
        definition: HyperbolicDefinition,
        secret: String,
        using http: any HTTPClient
    ) async throws -> HyperbolicReading {
        guard !secret.isEmpty else {
            throw ProviderError.needsAuthentication("Check the Hyperbolic API key.")
        }

        let request = HTTPRequest(
            method: "GET",
            url: definition.request.url,
            headers: definition.request.headers.mapValues {
                $0.replacingOccurrences(of: "{{secret}}", with: secret)
            }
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
            throw ProviderError.needsAuthentication("Check the Hyperbolic API key.")
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter)
        case 500..<600:
            throw ProviderError.network(NetworkMessages.connectionFailed)
        case 200:
            break
        default:
            throw ProviderError.unavailable("Hyperbolic balance is unavailable.")
        }

        let payload: JSONValue
        do {
            payload = try JSONValue.parse(response.body)
        } catch {
            throw HyperbolicFixtureError.invalidResponse
        }

        guard let raw = Self.value(at: definition.fact.path, in: payload),
              let cents = raw.doubleValue,
              let value = VercelAIGatewayInterpreter.renderUSD(.number(cents * definition.fact.scale)) else {
            throw HyperbolicFixtureError.invalidResponse
        }
        return HyperbolicReading(facts: [HyperbolicFactReading(label: definition.fact.label, value: value)])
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

struct HyperbolicFixture: Sendable {
    struct Response: Sendable {
        var status: Int?
        var headers: [String: String]
        var body: Data?
        var transportError: Bool
    }

    struct ExpectedRequest: Sendable, Equatable {
        var id: String
        var method: String
        var url: String
        var headers: [String: String]
    }

    enum Expected: Sendable {
        case error(name: String, retryAfterSeconds: Double?)
        case reading(facts: [HyperbolicFactReading])
    }

    var response: Response
    var expected: Expected
    var expectedRequests: [ExpectedRequest]?

    static func parse(_ data: Data) throws -> HyperbolicFixture {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw HyperbolicFixtureError.invalidFixture
        }

        let fields = try HyperbolicStrict.object(
            root,
            required: ["description", "now", "settings", "responses", "expect"],
            optional: ["expectRequests"]
        )
        _ = try HyperbolicStrict.text(fields["description"])
        guard Self.isTimestamp(try HyperbolicStrict.text(fields["now"])),
              try HyperbolicStrict.emptyObject(fields["settings"]) else {
            throw HyperbolicFixtureError.invalidFixture
        }

        let responses = try HyperbolicStrict.object(fields["responses"], required: ["balance"])
        guard responses.count == 1 else { throw HyperbolicFixtureError.invalidFixture }
        let responseFields = try HyperbolicStrict.object(
            responses["balance"],
            required: [],
            optional: ["status", "headers", "body", "bodyText", "transportError"]
        )
        let response: Response
        if let transportError = responseFields["transportError"] {
            guard transportError.boolValue == true,
                  Set(responseFields.keys) == ["transportError"] else {
                throw HyperbolicFixtureError.invalidFixture
            }
            response = Response(status: nil, headers: [:], body: nil, transportError: true)
        } else {
            guard (responseFields["body"] != nil) != (responseFields["bodyText"] != nil),
                  let status = HyperbolicStrict.integer(responseFields["status"]),
                  (100...599).contains(status) else {
                throw HyperbolicFixtureError.invalidFixture
            }

            let originalHeaders: [String: String]
            if let headersValue = responseFields["headers"] {
                originalHeaders = try HyperbolicStrict.stringObject(headersValue)
            } else {
                originalHeaders = [:]
            }
            var headers: [String: String] = [:]
            for (name, value) in originalHeaders {
                let normalized = name.lowercased()
                guard headers[normalized] == nil else { throw HyperbolicFixtureError.invalidFixture }
                headers[normalized] = value
            }

            let body: Data
            if let value = responseFields["body"] {
                body = try HyperbolicStrict.jsonData(value)
            } else if let text = responseFields["bodyText"]?.stringValue {
                body = Data(text.utf8)
            } else {
                throw HyperbolicFixtureError.invalidFixture
            }
            response = Response(status: status, headers: headers, body: body, transportError: false)
        }

        return HyperbolicFixture(
            response: response,
            expected: try Self.parseExpected(fields["expect"]),
            expectedRequests: try Self.parseExpectedRequests(fields["expectRequests"])
        )
    }

    private static func parseExpected(_ value: JSONValue?) throws -> Expected {
        guard let members = value?.objectValue else { throw HyperbolicFixtureError.invalidFixture }
        if let errorValue = members["error"] {
            let fields = try HyperbolicStrict.object(
                .object(members),
                required: ["error"],
                optional: ["retryAfterSeconds"]
            )
            let name = try HyperbolicStrict.text(errorValue)
            guard ["needsAuthentication", "rateLimited", "network", "unavailable", "invalidResponse"].contains(name) else {
                throw HyperbolicFixtureError.invalidFixture
            }
            let retryAfter: Double?
            if let retryValue = fields["retryAfterSeconds"] {
                guard name == "rateLimited",
                      let number = HyperbolicStrict.finiteNumber(retryValue),
                      HTTPResponse.sanitizedRetryAfter(number) != nil else {
                    throw HyperbolicFixtureError.invalidFixture
                }
                retryAfter = number
            } else {
                retryAfter = nil
            }
            return .error(name: name, retryAfterSeconds: retryAfter)
        }

        let fields = try HyperbolicStrict.object(
            .object(members),
            required: ["plan", "windows", "facts"]
        )
        guard fields["plan"]?.isNull == true,
              try HyperbolicStrict.emptyArray(fields["windows"]) else {
            throw HyperbolicFixtureError.invalidFixture
        }
        let facts = try HyperbolicStrict.array(fields["facts"]).map { value in
            let fact = try HyperbolicStrict.object(value, required: ["label", "value"])
            return HyperbolicFactReading(
                label: try HyperbolicStrict.text(fact["label"]),
                value: try HyperbolicStrict.text(fact["value"])
            )
        }
        guard !facts.isEmpty else { throw HyperbolicFixtureError.invalidFixture }
        return .reading(facts: facts)
    }

    private static func parseExpectedRequests(_ value: JSONValue?) throws -> [ExpectedRequest]? {
        guard let value else { return nil }
        return try HyperbolicStrict.array(value).map { value in
            let fields = try HyperbolicStrict.object(value, required: ["id", "method", "url", "headers"])
            return ExpectedRequest(
                id: try HyperbolicStrict.text(fields["id"]),
                method: try HyperbolicStrict.text(fields["method"]),
                url: try HyperbolicStrict.text(fields["url"]),
                headers: try HyperbolicStrict.stringObject(fields["headers"])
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

private enum HyperbolicFixtureError {
    static let invalidDefinition = ProviderError.invalidResponse(
        "The Hyperbolic fixture definition is invalid or uses unsupported syntax."
    )
    static let invalidFixture = ProviderError.invalidResponse(
        "The Hyperbolic conformance fixture is invalid or uses unsupported syntax."
    )
    static let invalidResponse = ProviderError.invalidResponse("The provider sent a response Cupo could not read.")
}

private enum HyperbolicStrict {
    static func object(
        _ value: JSONValue?,
        required: [String],
        optional: [String] = []
    ) throws -> [String: JSONValue] {
        guard let members = value?.objectValue else { throw HyperbolicFixtureError.invalidFixture }
        let keys = Set(members.keys)
        guard Set(required).isSubset(of: keys), keys.isSubset(of: Set(required).union(optional)) else {
            throw HyperbolicFixtureError.invalidFixture
        }
        return members
    }

    static func text(_ value: JSONValue?) throws -> String {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HyperbolicFixtureError.invalidFixture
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

    static func number(_ value: JSONValue?) throws -> Double {
        guard let number = finiteNumber(value) else { throw HyperbolicFixtureError.invalidFixture }
        return number
    }

    static func finiteNumber(_ value: JSONValue?) -> Double? {
        guard case .number(let number)? = value, number.isFinite else { return nil }
        return number
    }

    static func array(_ value: JSONValue?) throws -> [JSONValue] {
        guard let values = value?.arrayValue else { throw HyperbolicFixtureError.invalidFixture }
        return values
    }

    static func emptyArray(_ value: JSONValue?) throws -> Bool {
        try array(value).isEmpty
    }

    static func emptyObject(_ value: JSONValue?) throws -> Bool {
        guard let members = value?.objectValue else { throw HyperbolicFixtureError.invalidFixture }
        return members.isEmpty
    }

    static func stringArray(_ value: JSONValue?) throws -> [String] {
        try array(value).map { try text($0) }
    }

    static func stringObject(_ value: JSONValue?) throws -> [String: String] {
        guard let members = value?.objectValue else { throw HyperbolicFixtureError.invalidFixture }
        var result: [String: String] = [:]
        for (key, value) in members {
            guard !key.isEmpty, result[key] == nil else { throw HyperbolicFixtureError.invalidFixture }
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
            return try JSONSerialization.data(
                withJSONObject: bridge(value),
                options: [.fragmentsAllowed, .sortedKeys]
            )
        } catch {
            throw HyperbolicFixtureError.invalidFixture
        }
    }
}
