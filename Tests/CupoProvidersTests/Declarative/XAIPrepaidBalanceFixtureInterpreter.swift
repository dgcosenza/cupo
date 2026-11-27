import Foundation
import CupoCore

/// Offline-only evaluator for the checked-in xAI prepaid balance definition and fixtures.
/// It is test-target code: credentials and HTTP are supplied by each test, never loaded live.
struct XAIPrepaidBalanceDefinition: Sendable, Equatable {
    struct Request: Sendable, Equatable {
        var id: String
        var urlTemplate: String
        var headers: [String: String]

        func url(teamID: String) throws -> URL {
            guard !teamID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  teamID != ".",
                  teamID != "..",
                  let encodedTeamID = teamID.addingPercentEncoding(
                    withAllowedCharacters: CharacterSet(
                        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"
                    )
                  ) else {
                throw XAIPrepaidBalanceFixtureError.invalidResponse
            }

            let path = "/v1/billing/teams/\(encodedTeamID)/prepaid/balance"
            var components = URLComponents()
            components.scheme = "https"
            components.host = "management-api.x.ai"
            components.percentEncodedPath = path
            guard let url = components.url,
                  components.query == nil,
                  components.fragment == nil,
                  components.host == "management-api.x.ai",
                  components.percentEncodedPath == path else {
                throw XAIPrepaidBalanceFixtureError.invalidResponse
            }
            return url
        }
    }

    struct Fact: Sendable, Equatable {
        var label: String
        var path: String
        var scale: Double
        var negate: Bool
    }

    var request: Request
    var fact: Fact

    static func parse(_ data: Data) throws -> XAIPrepaidBalanceDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw XAIPrepaidBalanceFixtureError.invalidDefinition
        }

        do {
            let object = try XAIPrepaidBalanceStrict.object(
                root,
                required: [
                    "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                    "fallbackSymbol", "tintHex", "usagePageURL", "credentials", "requests", "windows", "facts",
                ]
            )
            guard XAIPrepaidBalanceStrict.integer(object["schema"]) == 1,
                  try XAIPrepaidBalanceStrict.text(object["id"]) == "xai-prepaid-balance",
                  try XAIPrepaidBalanceStrict.text(object["displayName"]) == "xAI prepaid credit",
                  try XAIPrepaidBalanceStrict.text(object["vendor"]) == "xAI",
                  try XAIPrepaidBalanceStrict.text(object["summary"])
                    == "Prepaid API credit left on one xAI team, read with a management key.",
                  try XAIPrepaidBalanceStrict.text(object["status"]) == "experimental",
                  try XAIPrepaidBalanceStrict.text(object["documentation"])
                    == "https://docs.x.ai/developers/rest-api-reference/management/billing",
                  try XAIPrepaidBalanceStrict.text(object["fallbackSymbol"]) == "creditcard",
                  try XAIPrepaidBalanceStrict.text(object["tintHex"]) == "#111111",
                  try XAIPrepaidBalanceStrict.text(object["usagePageURL"])
                    == "https://console.x.ai/team/default/billing",
                  try XAIPrepaidBalanceStrict.emptyArray(object["windows"]) else {
                throw XAIPrepaidBalanceFixtureError.invalidDefinition
            }

            let credentials = try XAIPrepaidBalanceStrict.object(
                object["credentials"],
                required: ["secret", "settings"]
            )
            let secret = try XAIPrepaidBalanceStrict.object(
                credentials["secret"],
                required: ["label", "env", "help"]
            )
            guard try XAIPrepaidBalanceStrict.text(secret["label"]) == "Management API key",
                  try XAIPrepaidBalanceStrict.stringArray(secret["env"]) == ["XAI_MANAGEMENT_API_KEY"],
                  try XAIPrepaidBalanceStrict.text(secret["help"])
                    == "A management key from the xAI console (Settings, Management Keys); it is a different credential from a regular API key." else {
                throw XAIPrepaidBalanceFixtureError.invalidDefinition
            }

            let settings = try XAIPrepaidBalanceStrict.array(credentials["settings"])
            guard settings.count == 1 else { throw XAIPrepaidBalanceFixtureError.invalidDefinition }
            let setting = try XAIPrepaidBalanceStrict.object(
                settings[0],
                required: ["key", "label", "placeholder", "help", "required"]
            )
            guard try XAIPrepaidBalanceStrict.text(setting["key"]) == "teamId",
                  try XAIPrepaidBalanceStrict.text(setting["label"]) == "Team ID",
                  try XAIPrepaidBalanceStrict.text(setting["placeholder"]) == "team-id",
                  try XAIPrepaidBalanceStrict.text(setting["help"])
                    == "The ID of the team whose prepaid credit is read; the management API takes it in the path.",
                  setting["required"]?.boolValue == true else {
                throw XAIPrepaidBalanceFixtureError.invalidDefinition
            }

            let template = "https://management-api.x.ai/v1/billing/teams/{{setting:teamId}}/prepaid/balance"
            let requests = try XAIPrepaidBalanceStrict.array(object["requests"])
            guard requests.count == 1 else { throw XAIPrepaidBalanceFixtureError.invalidDefinition }
            let requestFields = try XAIPrepaidBalanceStrict.object(
                requests[0],
                required: ["id", "method", "url", "headers"]
            )
            let headers = try XAIPrepaidBalanceStrict.stringObject(requestFields["headers"])
            guard try XAIPrepaidBalanceStrict.text(requestFields["id"]) == "prepaidBalance",
                  try XAIPrepaidBalanceStrict.text(requestFields["method"]) == "GET",
                  try XAIPrepaidBalanceStrict.text(requestFields["url"]) == template,
                  headers == ["Authorization": "Bearer {{secret}}"] else {
                throw XAIPrepaidBalanceFixtureError.invalidDefinition
            }

            let facts = try XAIPrepaidBalanceStrict.array(object["facts"])
            guard facts.count == 1 else { throw XAIPrepaidBalanceFixtureError.invalidDefinition }
            let factFields = try XAIPrepaidBalanceStrict.object(
                facts[0],
                required: ["label", "value", "style", "currency"]
            )
            let source = try XAIPrepaidBalanceStrict.object(
                factFields["value"],
                required: ["path", "scale", "negate"]
            )
            let fact = Fact(
                label: try XAIPrepaidBalanceStrict.text(factFields["label"]),
                path: try XAIPrepaidBalanceStrict.text(source["path"]),
                scale: try XAIPrepaidBalanceStrict.number(source["scale"]),
                negate: source["negate"]?.boolValue == true
            )
            guard fact == Fact(label: "Prepaid credit left", path: "total.val", scale: 0.01, negate: true),
                  source["negate"]?.boolValue == true,
                  try XAIPrepaidBalanceStrict.text(factFields["style"]) == "currency",
                  try XAIPrepaidBalanceStrict.text(factFields["currency"]) == "USD" else {
                throw XAIPrepaidBalanceFixtureError.invalidDefinition
            }

            return XAIPrepaidBalanceDefinition(
                request: Request(id: "prepaidBalance", urlTemplate: template, headers: headers),
                fact: fact
            )
        } catch {
            throw XAIPrepaidBalanceFixtureError.invalidDefinition
        }
    }
}

struct XAIPrepaidBalanceFactReading: Sendable, Equatable {
    var label: String
    var value: String
}

struct XAIPrepaidBalanceReading: Sendable, Equatable {
    var facts: [XAIPrepaidBalanceFactReading]
}

enum XAIPrepaidBalanceFixtureInterpreter {
    static func read(
        definition: XAIPrepaidBalanceDefinition,
        teamID: String,
        secret: String,
        using http: any HTTPClient
    ) async throws -> XAIPrepaidBalanceReading {
        guard !secret.isEmpty else {
            throw ProviderError.needsAuthentication("Check the xAI management API key.")
        }
        let url = try definition.request.url(teamID: teamID)
        let request = HTTPRequest(
            method: "GET",
            url: url,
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
            throw ProviderError.needsAuthentication("Check the xAI management API key.")
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter)
        case 500..<600:
            throw ProviderError.network(NetworkMessages.connectionFailed)
        case 200:
            break
        default:
            throw ProviderError.unavailable("xAI prepaid balance is unavailable.")
        }

        let payload: JSONValue
        do {
            payload = try JSONValue.parse(response.body)
        } catch {
            throw XAIPrepaidBalanceFixtureError.invalidResponse
        }
        guard let raw = Self.value(at: definition.fact.path, in: payload),
              let parsed = raw.doubleValue else {
            throw XAIPrepaidBalanceFixtureError.invalidResponse
        }
        let scaled = parsed * definition.fact.scale
        let renderedValue = definition.fact.negate ? -scaled : scaled
        guard renderedValue.isFinite,
              let rendered = VercelAIGatewayInterpreter.renderUSD(.number(renderedValue)) else {
            throw XAIPrepaidBalanceFixtureError.invalidResponse
        }
        return XAIPrepaidBalanceReading(
            facts: [XAIPrepaidBalanceFactReading(label: definition.fact.label, value: rendered)]
        )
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

struct XAIPrepaidBalanceFixture: Sendable {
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
        case reading(facts: [XAIPrepaidBalanceFactReading])
    }

    var teamID: String
    var response: Response
    var expected: Expected
    var expectedRequests: [ExpectedRequest]?

    static func parse(_ data: Data) throws -> XAIPrepaidBalanceFixture {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw XAIPrepaidBalanceFixtureError.invalidFixture
        }
        let fields = try XAIPrepaidBalanceStrict.object(
            root,
            required: ["description", "now", "settings", "responses", "expect"],
            optional: ["expectRequests"]
        )
        _ = try XAIPrepaidBalanceStrict.text(fields["description"])
        guard Self.isTimestamp(try XAIPrepaidBalanceStrict.text(fields["now"])) else {
            throw XAIPrepaidBalanceFixtureError.invalidFixture
        }
        let settings = try XAIPrepaidBalanceStrict.object(fields["settings"], required: ["teamId"])
        let teamID = try XAIPrepaidBalanceStrict.text(settings["teamId"])

        let responses = try XAIPrepaidBalanceStrict.object(fields["responses"], required: ["prepaidBalance"])
        guard responses.count == 1 else { throw XAIPrepaidBalanceFixtureError.invalidFixture }
        let responseFields = try XAIPrepaidBalanceStrict.object(
            responses["prepaidBalance"],
            required: [],
            optional: ["status", "headers", "body", "bodyText", "transportError"]
        )
        let response: Response
        if let transportError = responseFields["transportError"] {
            guard transportError.boolValue == true,
                  Set(responseFields.keys) == ["transportError"] else {
                throw XAIPrepaidBalanceFixtureError.invalidFixture
            }
            response = Response(status: nil, headers: [:], body: nil, transportError: true)
        } else {
            guard (responseFields["body"] != nil) != (responseFields["bodyText"] != nil),
                  let status = XAIPrepaidBalanceStrict.integer(responseFields["status"]),
                  (100...599).contains(status) else {
                throw XAIPrepaidBalanceFixtureError.invalidFixture
            }

            let originalHeaders = try responseFields["headers"].map {
                try XAIPrepaidBalanceStrict.stringObject($0)
            } ?? [:]
            var headers: [String: String] = [:]
            for (name, value) in originalHeaders {
                let normalized = name.lowercased()
                guard headers[normalized] == nil else { throw XAIPrepaidBalanceFixtureError.invalidFixture }
                headers[normalized] = value
            }

            let body: Data
            if let value = responseFields["body"] {
                body = try XAIPrepaidBalanceStrict.jsonData(value)
            } else if let text = responseFields["bodyText"]?.stringValue {
                body = Data(text.utf8)
            } else {
                throw XAIPrepaidBalanceFixtureError.invalidFixture
            }
            response = Response(status: status, headers: headers, body: body, transportError: false)
        }

        return XAIPrepaidBalanceFixture(
            teamID: teamID,
            response: response,
            expected: try Self.parseExpected(fields["expect"]),
            expectedRequests: try Self.parseExpectedRequests(fields["expectRequests"])
        )
    }

    private static func parseExpected(_ value: JSONValue?) throws -> Expected {
        guard let members = value?.objectValue else { throw XAIPrepaidBalanceFixtureError.invalidFixture }
        if let errorValue = members["error"] {
            let fields = try XAIPrepaidBalanceStrict.object(
                .object(members),
                required: ["error"],
                optional: ["retryAfterSeconds"]
            )
            let name = try XAIPrepaidBalanceStrict.text(errorValue)
            guard ["needsAuthentication", "rateLimited", "network", "unavailable", "invalidResponse"].contains(name) else {
                throw XAIPrepaidBalanceFixtureError.invalidFixture
            }
            let retryAfter: Double?
            if let retryValue = fields["retryAfterSeconds"] {
                guard name == "rateLimited",
                      let seconds = XAIPrepaidBalanceStrict.finiteNumber(retryValue),
                      HTTPResponse.sanitizedRetryAfter(seconds) != nil else {
                    throw XAIPrepaidBalanceFixtureError.invalidFixture
                }
                retryAfter = seconds
            } else {
                retryAfter = nil
            }
            return .error(name: name, retryAfterSeconds: retryAfter)
        }

        let fields = try XAIPrepaidBalanceStrict.object(
            .object(members),
            required: ["plan", "windows", "facts"]
        )
        guard fields["plan"]?.isNull == true,
              try XAIPrepaidBalanceStrict.emptyArray(fields["windows"]) else {
            throw XAIPrepaidBalanceFixtureError.invalidFixture
        }
        let facts = try XAIPrepaidBalanceStrict.array(fields["facts"]).map { value in
            let fact = try XAIPrepaidBalanceStrict.object(value, required: ["label", "value"])
            return XAIPrepaidBalanceFactReading(
                label: try XAIPrepaidBalanceStrict.text(fact["label"]),
                value: try XAIPrepaidBalanceStrict.text(fact["value"])
            )
        }
        guard !facts.isEmpty else { throw XAIPrepaidBalanceFixtureError.invalidFixture }
        return .reading(facts: facts)
    }

    private static func parseExpectedRequests(_ value: JSONValue?) throws -> [ExpectedRequest]? {
        guard let value else { return nil }
        return try XAIPrepaidBalanceStrict.array(value).map { value in
            let fields = try XAIPrepaidBalanceStrict.object(value, required: ["id", "method", "url", "headers"])
            return ExpectedRequest(
                id: try XAIPrepaidBalanceStrict.text(fields["id"]),
                method: try XAIPrepaidBalanceStrict.text(fields["method"]),
                url: try XAIPrepaidBalanceStrict.text(fields["url"]),
                headers: try XAIPrepaidBalanceStrict.stringObject(fields["headers"])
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

private enum XAIPrepaidBalanceFixtureError {
    static let invalidDefinition = ProviderError.invalidResponse(
        "The xAI prepaid balance fixture definition is invalid or uses unsupported syntax."
    )
    static let invalidFixture = ProviderError.invalidResponse(
        "The xAI prepaid balance conformance fixture is invalid or uses unsupported syntax."
    )
    static let invalidResponse = ProviderError.invalidResponse("The provider sent a response Cupo could not read.")
}

private enum XAIPrepaidBalanceStrict {
    static func object(
        _ value: JSONValue?,
        required: [String],
        optional: [String] = []
    ) throws -> [String: JSONValue] {
        guard let members = value?.objectValue else { throw XAIPrepaidBalanceFixtureError.invalidFixture }
        let keys = Set(members.keys)
        guard Set(required).isSubset(of: keys), keys.isSubset(of: Set(required).union(optional)) else {
            throw XAIPrepaidBalanceFixtureError.invalidFixture
        }
        return members
    }

    static func text(_ value: JSONValue?) throws -> String {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw XAIPrepaidBalanceFixtureError.invalidFixture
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
        guard let number = finiteNumber(value) else { throw XAIPrepaidBalanceFixtureError.invalidFixture }
        return number
    }

    static func finiteNumber(_ value: JSONValue?) -> Double? {
        guard case .number(let number)? = value, number.isFinite else { return nil }
        return number
    }

    static func array(_ value: JSONValue?) throws -> [JSONValue] {
        guard let values = value?.arrayValue else { throw XAIPrepaidBalanceFixtureError.invalidFixture }
        return values
    }

    static func emptyArray(_ value: JSONValue?) throws -> Bool {
        try array(value).isEmpty
    }

    static func stringArray(_ value: JSONValue?) throws -> [String] {
        try array(value).map { try text($0) }
    }

    static func stringObject(_ value: JSONValue?) throws -> [String: String] {
        guard let members = value?.objectValue else { throw XAIPrepaidBalanceFixtureError.invalidFixture }
        var result: [String: String] = [:]
        for (key, value) in members {
            guard !key.isEmpty, result[key] == nil else { throw XAIPrepaidBalanceFixtureError.invalidFixture }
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
            throw XAIPrepaidBalanceFixtureError.invalidFixture
        }
    }
}
