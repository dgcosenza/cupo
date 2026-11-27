import Foundation
import CupoCore

/// Offline-only evaluator for the checked-in Novita balance definition and fixtures.
/// This lives in the test target and accepts only a caller-supplied secret and HTTP client.
struct NovitaDefinition: Sendable, Equatable {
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
    var facts: [Fact]

    static func parse(_ data: Data) throws -> NovitaDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw NovitaFixtureError.invalidDefinition
        }

        do {
            let object = try NovitaStrict.object(
                root,
                required: [
                    "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                    "fallbackSymbol", "tintHex", "credentials", "requests", "windows", "facts",
                ]
            )
            let endpoint = "https://api.novita.ai/openapi/v1/billing/balance/detail"
            guard NovitaStrict.integer(object["schema"]) == 1,
                  try NovitaStrict.text(object["id"]) == "novita",
                  try NovitaStrict.text(object["displayName"]) == "Novita AI balance",
                  try NovitaStrict.text(object["vendor"]) == "Novita AI",
                  try NovitaStrict.text(object["summary"])
                    == "Credit balance, top-up balance, credit limit and amount owed of a Novita AI account, in US dollars.",
                  try NovitaStrict.text(object["status"]) == "experimental",
                  try NovitaStrict.text(object["documentation"])
                    == "https://docs.novita.ai/api-reference/basic-get-user-balance.md",
                  try NovitaStrict.text(object["fallbackSymbol"]) == "creditcard",
                  try NovitaStrict.text(object["tintHex"]) == "#4F46E5",
                  try NovitaStrict.emptyArray(object["windows"]),
                  let url = URL(string: endpoint) else {
                throw NovitaFixtureError.invalidDefinition
            }

            let credentials = try NovitaStrict.object(object["credentials"], required: ["secret", "settings"])
            let secret = try NovitaStrict.object(credentials["secret"], required: ["label", "env", "help"])
            guard try NovitaStrict.text(secret["label"]) == "API key",
                  try NovitaStrict.stringArray(secret["env"]) == ["NOVITA_API_KEY"],
                  try NovitaStrict.text(secret["help"])
                    == "An API key of the Novita AI account whose balance is read.",
                  try NovitaStrict.emptyArray(credentials["settings"]) else {
                throw NovitaFixtureError.invalidDefinition
            }

            let requests = try NovitaStrict.array(object["requests"])
            guard requests.count == 1 else { throw NovitaFixtureError.invalidDefinition }
            let requestFields = try NovitaStrict.object(
                requests[0],
                required: ["id", "method", "url", "headers"]
            )
            let headers = try NovitaStrict.stringObject(requestFields["headers"])
            guard try NovitaStrict.text(requestFields["id"]) == "balance",
                  try NovitaStrict.text(requestFields["method"]) == "GET",
                  try NovitaStrict.text(requestFields["url"]) == endpoint,
                  headers == [
                    "Authorization": "Bearer {{secret}}",
                    "Content-Type": "application/json",
                  ] else {
                throw NovitaFixtureError.invalidDefinition
            }

            let facts = try NovitaStrict.array(object["facts"]).map { value -> Fact in
                let fields = try NovitaStrict.object(value, required: ["label", "value", "style", "currency"])
                let source = try NovitaStrict.object(fields["value"], required: ["path", "scale"])
                guard try NovitaStrict.text(fields["style"]) == "currency",
                      try NovitaStrict.text(fields["currency"]) == "USD" else {
                    throw NovitaFixtureError.invalidDefinition
                }
                return Fact(
                    label: try NovitaStrict.text(fields["label"]),
                    path: try NovitaStrict.text(source["path"]),
                    scale: try NovitaStrict.number(source["scale"])
                )
            }
            let expectedFacts = [
                Fact(label: "Credit balance", path: "availableBalance", scale: 0.0001),
                Fact(label: "Top-up balance", path: "cashBalance", scale: 0.0001),
                Fact(label: "Credit limit", path: "creditLimit", scale: 0.0001),
                Fact(label: "Amount owed", path: "outstandingInvoices", scale: 0.0001),
            ]
            guard facts == expectedFacts else { throw NovitaFixtureError.invalidDefinition }

            return NovitaDefinition(
                request: Request(id: "balance", url: url, headers: headers),
                facts: facts
            )
        } catch {
            throw NovitaFixtureError.invalidDefinition
        }
    }
}

struct NovitaFactReading: Sendable, Equatable {
    var label: String
    var value: String
}

struct NovitaReading: Sendable, Equatable {
    var facts: [NovitaFactReading]
}

enum NovitaFixtureInterpreter {
    static func read(
        definition: NovitaDefinition,
        secret: String,
        using http: any HTTPClient
    ) async throws -> NovitaReading {
        guard !secret.isEmpty else {
            throw ProviderError.needsAuthentication("Check the Novita API key.")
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
            throw ProviderError.needsAuthentication("Check the Novita API key.")
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter)
        case 500..<600:
            throw ProviderError.network(NetworkMessages.connectionFailed)
        case 200:
            break
        default:
            throw ProviderError.unavailable("Novita balance is unavailable.")
        }

        let payload: JSONValue
        do {
            payload = try JSONValue.parse(response.body)
        } catch {
            throw NovitaFixtureError.invalidResponse
        }

        let facts = definition.facts.compactMap { fact -> NovitaFactReading? in
            guard let raw = Self.value(at: fact.path, in: payload),
                  let amount = raw.doubleValue,
                  let rendered = VercelAIGatewayInterpreter.renderUSD(.number(amount * fact.scale)) else {
                return nil
            }
            return NovitaFactReading(label: fact.label, value: rendered)
        }
        guard !facts.isEmpty else { throw NovitaFixtureError.invalidResponse }
        return NovitaReading(facts: facts)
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

struct NovitaFixture: Sendable {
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
        case reading(facts: [NovitaFactReading])
    }

    var response: Response
    var expected: Expected
    var expectedRequests: [ExpectedRequest]?

    static func parse(_ data: Data) throws -> NovitaFixture {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw NovitaFixtureError.invalidFixture
        }
        let fields = try NovitaStrict.object(
            root,
            required: ["description", "now", "settings", "responses", "expect"],
            optional: ["expectRequests"]
        )
        _ = try NovitaStrict.text(fields["description"])
        guard Self.isTimestamp(try NovitaStrict.text(fields["now"])),
              try NovitaStrict.emptyObject(fields["settings"]) else {
            throw NovitaFixtureError.invalidFixture
        }

        let responses = try NovitaStrict.object(fields["responses"], required: ["balance"])
        guard responses.count == 1 else { throw NovitaFixtureError.invalidFixture }
        let responseFields = try NovitaStrict.object(
            responses["balance"],
            required: [],
            optional: ["status", "headers", "body", "bodyText", "transportError"]
        )
        let response: Response
        if let transportError = responseFields["transportError"] {
            guard transportError.boolValue == true,
                  Set(responseFields.keys) == ["transportError"] else {
                throw NovitaFixtureError.invalidFixture
            }
            response = Response(status: nil, headers: [:], body: nil, transportError: true)
        } else {
            guard (responseFields["body"] != nil) != (responseFields["bodyText"] != nil),
                  let status = NovitaStrict.integer(responseFields["status"]),
                  (100...599).contains(status) else {
                throw NovitaFixtureError.invalidFixture
            }

            let originalHeaders = try responseFields["headers"].map {
                try NovitaStrict.stringObject($0)
            } ?? [:]
            var headers: [String: String] = [:]
            for (name, value) in originalHeaders {
                let normalized = name.lowercased()
                guard headers[normalized] == nil else { throw NovitaFixtureError.invalidFixture }
                headers[normalized] = value
            }

            let body: Data
            if let value = responseFields["body"] {
                body = try NovitaStrict.jsonData(value)
            } else if let text = responseFields["bodyText"]?.stringValue {
                body = Data(text.utf8)
            } else {
                throw NovitaFixtureError.invalidFixture
            }
            response = Response(status: status, headers: headers, body: body, transportError: false)
        }

        return NovitaFixture(
            response: response,
            expected: try Self.parseExpected(fields["expect"]),
            expectedRequests: try Self.parseExpectedRequests(fields["expectRequests"])
        )
    }

    private static func parseExpected(_ value: JSONValue?) throws -> Expected {
        guard let members = value?.objectValue else { throw NovitaFixtureError.invalidFixture }
        if let errorValue = members["error"] {
            let fields = try NovitaStrict.object(
                .object(members),
                required: ["error"],
                optional: ["retryAfterSeconds"]
            )
            let name = try NovitaStrict.text(errorValue)
            guard ["needsAuthentication", "rateLimited", "network", "unavailable", "invalidResponse"].contains(name) else {
                throw NovitaFixtureError.invalidFixture
            }
            let retryAfter: Double?
            if let retryValue = fields["retryAfterSeconds"] {
                guard name == "rateLimited",
                      let seconds = NovitaStrict.finiteNumber(retryValue),
                      HTTPResponse.sanitizedRetryAfter(seconds) != nil else {
                    throw NovitaFixtureError.invalidFixture
                }
                retryAfter = seconds
            } else {
                retryAfter = nil
            }
            return .error(name: name, retryAfterSeconds: retryAfter)
        }

        let fields = try NovitaStrict.object(.object(members), required: ["plan", "windows", "facts"])
        guard fields["plan"]?.isNull == true,
              try NovitaStrict.emptyArray(fields["windows"]) else {
            throw NovitaFixtureError.invalidFixture
        }
        let facts = try NovitaStrict.array(fields["facts"]).map { value in
            let fact = try NovitaStrict.object(value, required: ["label", "value"])
            return NovitaFactReading(
                label: try NovitaStrict.text(fact["label"]),
                value: try NovitaStrict.text(fact["value"])
            )
        }
        guard !facts.isEmpty else { throw NovitaFixtureError.invalidFixture }
        return .reading(facts: facts)
    }

    private static func parseExpectedRequests(_ value: JSONValue?) throws -> [ExpectedRequest]? {
        guard let value else { return nil }
        return try NovitaStrict.array(value).map { value in
            let fields = try NovitaStrict.object(value, required: ["id", "method", "url", "headers"])
            return ExpectedRequest(
                id: try NovitaStrict.text(fields["id"]),
                method: try NovitaStrict.text(fields["method"]),
                url: try NovitaStrict.text(fields["url"]),
                headers: try NovitaStrict.stringObject(fields["headers"])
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

private enum NovitaFixtureError {
    static let invalidDefinition = ProviderError.invalidResponse(
        "The Novita fixture definition is invalid or uses unsupported syntax."
    )
    static let invalidFixture = ProviderError.invalidResponse(
        "The Novita conformance fixture is invalid or uses unsupported syntax."
    )
    static let invalidResponse = ProviderError.invalidResponse("The provider sent a response Cupo could not read.")
}

private enum NovitaStrict {
    static func object(
        _ value: JSONValue?,
        required: [String],
        optional: [String] = []
    ) throws -> [String: JSONValue] {
        guard let members = value?.objectValue else { throw NovitaFixtureError.invalidFixture }
        let keys = Set(members.keys)
        guard Set(required).isSubset(of: keys), keys.isSubset(of: Set(required).union(optional)) else {
            throw NovitaFixtureError.invalidFixture
        }
        return members
    }

    static func text(_ value: JSONValue?) throws -> String {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NovitaFixtureError.invalidFixture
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
        guard let number = finiteNumber(value) else { throw NovitaFixtureError.invalidFixture }
        return number
    }

    static func finiteNumber(_ value: JSONValue?) -> Double? {
        guard case .number(let number)? = value, number.isFinite else { return nil }
        return number
    }

    static func array(_ value: JSONValue?) throws -> [JSONValue] {
        guard let values = value?.arrayValue else { throw NovitaFixtureError.invalidFixture }
        return values
    }

    static func emptyArray(_ value: JSONValue?) throws -> Bool {
        try array(value).isEmpty
    }

    static func emptyObject(_ value: JSONValue?) throws -> Bool {
        guard let members = value?.objectValue else { throw NovitaFixtureError.invalidFixture }
        return members.isEmpty
    }

    static func stringArray(_ value: JSONValue?) throws -> [String] {
        try array(value).map { try text($0) }
    }

    static func stringObject(_ value: JSONValue?) throws -> [String: String] {
        guard let members = value?.objectValue else { throw NovitaFixtureError.invalidFixture }
        var result: [String: String] = [:]
        for (key, value) in members {
            guard !key.isEmpty, result[key] == nil else { throw NovitaFixtureError.invalidFixture }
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
            throw NovitaFixtureError.invalidFixture
        }
    }
}
