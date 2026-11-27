import Foundation
import CupoCore

/// Offline-only evaluator for the checked-in StepFun definition and fixtures.
///
/// This file belongs to the test target. It is not registered as a provider and accepts only
/// the fixed StepFun GET definition plus a caller-supplied marker secret and scripted HTTP client.
struct StepFunDefinition: Sendable, Equatable {
    enum FactStyle: String, Sendable {
        case number
        case capitalized
    }

    struct Fact: Sendable, Equatable {
        var label: String
        var path: String
        var style: FactStyle
    }

    struct Request: Sendable, Equatable {
        var id: String
        var url: URL
        var headerName: String
        var headerTemplate: String
    }

    var request: Request
    var facts: [Fact]

    static func parse(_ data: Data) throws -> StepFunDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw StepFunFixtureError.invalidDefinition
        }

        let object = try StepFunStrict.object(
            root,
            required: [
                "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                "fallbackSymbol", "tintHex", "credentials", "requests", "windows", "facts",
            ]
        )
        guard StepFunStrict.integer(object["schema"]) == 1,
              try StepFunStrict.text(object["id"]) == "stepfun",
              ["experimental", "verified"].contains(try StepFunStrict.text(object["status"])),
              !(try StepFunStrict.text(object["displayName"])).isEmpty,
              !(try StepFunStrict.text(object["vendor"])).isEmpty,
              !(try StepFunStrict.text(object["summary"])).isEmpty,
              Self.isHTTPSURL(try StepFunStrict.text(object["documentation"])),
              try StepFunStrict.text(object["fallbackSymbol"]) == "creditcard",
              try StepFunStrict.text(object["tintHex"]).range(
                of: "^#[0-9A-Fa-f]{6}$",
                options: .regularExpression
              ) != nil else {
            throw StepFunFixtureError.invalidDefinition
        }

        let credentials = try StepFunStrict.object(object["credentials"], required: ["secret", "settings"])
        let secret = try StepFunStrict.object(
            credentials["secret"],
            required: ["label", "env"],
            optional: ["help"]
        )
        guard try StepFunStrict.text(secret["label"]) == "API key",
              try StepFunStrict.stringArray(secret["env"]).isEmpty,
              try StepFunStrict.emptyArray(credentials["settings"]) else {
            throw StepFunFixtureError.invalidDefinition
        }
        if let help = secret["help"] { _ = try StepFunStrict.text(help) }

        let requests = try StepFunStrict.array(object["requests"])
        guard requests.count == 1 else { throw StepFunFixtureError.invalidDefinition }
        let requestFields = try StepFunStrict.object(
            requests[0],
            required: ["id", "method", "url", "headers"]
        )
        guard try StepFunStrict.text(requestFields["id"]) == "account",
              try StepFunStrict.text(requestFields["method"]) == "GET",
              try StepFunStrict.text(requestFields["url"]) == "https://api.stepfun.com/v1/accounts" else {
            throw StepFunFixtureError.invalidDefinition
        }
        let headers = try StepFunStrict.stringObject(requestFields["headers"])
        guard headers == ["Authorization": "Bearer {{secret}}"],
              let url = URL(string: "https://api.stepfun.com/v1/accounts") else {
            throw StepFunFixtureError.invalidDefinition
        }

        guard try StepFunStrict.emptyArray(object["windows"]) else {
            throw StepFunFixtureError.invalidDefinition
        }
        let facts = try StepFunStrict.array(object["facts"]).map { value -> Fact in
            let fields = try StepFunStrict.object(value, required: ["label", "value", "style"])
            let source = try StepFunStrict.object(fields["value"], required: ["path"])
            guard let style = FactStyle(rawValue: try StepFunStrict.text(fields["style"])) else {
                throw StepFunFixtureError.invalidDefinition
            }
            return Fact(
                label: try StepFunStrict.text(fields["label"]),
                path: try StepFunStrict.text(source["path"]),
                style: style
            )
        }
        let supportedFacts = [
            Fact(label: "Available balance", path: "balance", style: .number),
            Fact(label: "Total top-ups", path: "total_cash_balance", style: .number),
            Fact(label: "Total gifts", path: "total_voucher_balance", style: .number),
            Fact(label: "Account type", path: "type", style: .capitalized),
        ]
        guard facts == supportedFacts else { throw StepFunFixtureError.invalidDefinition }

        return StepFunDefinition(
            request: Request(
                id: "account",
                url: url,
                headerName: "Authorization",
                headerTemplate: "Bearer {{secret}}"
            ),
            facts: facts
        )
    }

    private static func isHTTPSURL(_ value: String) -> Bool {
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host,
              !host.isEmpty,
              components.user == nil,
              components.password == nil else {
            return false
        }
        return true
    }
}

struct StepFunFactReading: Sendable, Equatable {
    var label: String
    var value: String
}

struct StepFunReading: Sendable, Equatable {
    var plan: String? = nil
    var windows: [String] = []
    var facts: [StepFunFactReading]
}

enum StepFunInterpreter {
    static func read(
        definition: StepFunDefinition,
        secret: String,
        using http: any HTTPClient
    ) async throws -> StepFunReading {
        guard !secret.isEmpty else {
            throw ProviderError.needsAuthentication("Check the API key.")
        }

        let request = HTTPRequest(
            method: "GET",
            url: definition.request.url,
            headers: [
                definition.request.headerName:
                    definition.request.headerTemplate.replacingOccurrences(of: "{{secret}}", with: secret),
            ]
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
            throw ProviderError.needsAuthentication("Check the API key.")
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter)
        case 500..<600:
            throw ProviderError.network(NetworkMessages.connectionFailed)
        case 200:
            break
        default:
            throw ProviderError.unavailable("The provider has no usage available for this account.")
        }

        let payload: JSONValue
        do {
            payload = try JSONValue.parse(response.body)
        } catch {
            throw StepFunFixtureError.invalidResponse
        }

        let facts = definition.facts.compactMap { fact -> StepFunFactReading? in
            guard let raw = Self.value(at: fact.path, in: payload),
                  let rendered = Self.render(raw, style: fact.style) else {
                return nil
            }
            return StepFunFactReading(label: fact.label, value: rendered)
        }
        guard !facts.isEmpty else { throw StepFunFixtureError.invalidResponse }
        return StepFunReading(facts: facts)
    }

    static func render(_ value: JSONValue, style: StepFunDefinition.FactStyle) -> String? {
        switch style {
        case .number:
            guard let number = value.doubleValue else { return nil }
            return renderNumber(number)
        case .capitalized:
            guard let text = value.stringValue else { return nil }
            return capitalizeFirstLetter(text)
        }
    }

    static func capitalizeFirstLetter(_ value: String) -> String {
        for index in value.indices {
            let character = value[index]
            guard character.unicodeScalars.contains(where: CharacterSet.letters.contains) else { continue }
            let next = value.index(after: index)
            return String(value[..<index]) + String(character).uppercased() + String(value[next...])
        }
        return value
    }

    static func renderNumber(_ value: Double) -> String? {
        guard value.isFinite else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.maximumIntegerDigits = 340
        formatter.roundingMode = .halfEven
        return formatter.string(from: NSNumber(value: value))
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

struct StepFunFixture {
    struct Response {
        var status: Int?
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

    struct ExpectedReading {
        var plan: String?
        var comparesPlan: Bool
        var comparesWindows: Bool
        var facts: [StepFunFactReading]?
    }

    enum Expected {
        case error(name: String, retryAfterSeconds: Double?)
        case reading(ExpectedReading)
    }

    var response: Response
    var expected: Expected
    var expectedRequests: [ExpectedRequest]?

    static func parse(_ data: Data, requestID: String) throws -> StepFunFixture {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw StepFunFixtureError.invalidFixture
        }
        let fields = try StepFunStrict.object(
            root,
            required: ["description", "now", "settings", "responses", "expect"],
            optional: ["expectRequests"]
        )
        _ = try StepFunStrict.text(fields["description"])
        let now = try StepFunStrict.text(fields["now"])
        guard isTimestamp(now) else { throw StepFunFixtureError.invalidFixture }
        guard try StepFunStrict.emptyObject(fields["settings"]) else {
            throw StepFunFixtureError.invalidFixture
        }
        guard let responses = fields["responses"]?.objectValue,
              responses.count == 1,
              let responseValue = responses[requestID] else {
            throw StepFunFixtureError.invalidFixture
        }

        let responseFields = try StepFunStrict.object(
            responseValue,
            required: [],
            optional: ["status", "headers", "body", "bodyText", "transportError"]
        )
        let response: Response
        if let transportError = responseFields["transportError"] {
            guard StepFunStrict.boolean(transportError) == true,
                  Set(responseFields.keys) == ["transportError"] else {
                throw StepFunFixtureError.invalidFixture
            }
            response = Response(status: nil, headers: [:], body: Data(), transportError: true)
        } else {
            guard (responseFields["body"] != nil) != (responseFields["bodyText"] != nil),
                  let status = StepFunStrict.integer(responseFields["status"]),
                  (100...599).contains(status) else {
                throw StepFunFixtureError.invalidFixture
            }
            let headers = try responseFields["headers"].map(StepFunStrict.stringObject) ?? [:]
            let body: Data
            if let bodyValue = responseFields["body"] {
                body = try StepFunStrict.jsonData(bodyValue)
            } else if let bodyText = responseFields["bodyText"]?.stringValue {
                body = Data(bodyText.utf8)
            } else {
                throw StepFunFixtureError.invalidFixture
            }
            response = Response(status: status, headers: StepFunStrict.lowercaseKeys(headers), body: body)
        }

        return StepFunFixture(
            response: response,
            expected: try parseExpected(fields["expect"]),
            expectedRequests: try parseExpectedRequests(fields["expectRequests"])
        )
    }

    private static func isTimestamp(_ value: String) -> Bool {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if formatter.date(from: value) != nil { return true }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value) != nil
    }

    private static func parseExpected(_ value: JSONValue?) throws -> Expected {
        guard let members = value?.objectValue else { throw StepFunFixtureError.invalidFixture }
        if let errorValue = members["error"] {
            let fields = try StepFunStrict.object(
                .object(members),
                required: ["error"],
                optional: ["retryAfterSeconds"]
            )
            let name = try StepFunStrict.text(errorValue)
            guard ["needsAuthentication", "rateLimited", "network", "unavailable", "invalidResponse"].contains(name) else {
                throw StepFunFixtureError.invalidFixture
            }
            let retryValue = fields["retryAfterSeconds"]
            let retryAfter = retryValue.flatMap(StepFunStrict.number)
            guard retryValue == nil || (
                name == "rateLimited"
                    && retryAfter.map { $0 >= 0 && $0 <= HTTPResponse.maximumRetryAfter } == true
            ) else {
                throw StepFunFixtureError.invalidFixture
            }
            return .error(name: name, retryAfterSeconds: retryAfter)
        }

        let fields = try StepFunStrict.object(
            .object(members),
            required: [],
            optional: ["plan", "windows", "facts"]
        )
        guard !fields.isEmpty else { throw StepFunFixtureError.invalidFixture }
        let planValue = fields["plan"]
        let plan: String?
        if let planValue, !planValue.isNull {
            plan = try StepFunStrict.text(planValue)
        } else {
            plan = nil
        }
        if fields["windows"] != nil {
            guard try StepFunStrict.emptyArray(fields["windows"]) else {
                throw StepFunFixtureError.invalidFixture
            }
        }
        let facts: [StepFunFactReading]?
        if let factsValue = fields["facts"] {
            facts = try StepFunStrict.array(factsValue).map { value -> StepFunFactReading in
                let fact = try StepFunStrict.object(value, required: ["label", "value"])
                return StepFunFactReading(
                    label: try StepFunStrict.text(fact["label"]),
                    value: try StepFunStrict.text(fact["value"])
                )
            }
        } else {
            facts = nil
        }
        return .reading(ExpectedReading(
            plan: plan,
            comparesPlan: fields["plan"] != nil,
            comparesWindows: fields["windows"] != nil,
            facts: facts
        ))
    }

    private static func parseExpectedRequests(_ value: JSONValue?) throws -> [ExpectedRequest]? {
        guard let value else { return nil }
        return try StepFunStrict.array(value).map { request in
            let fields = try StepFunStrict.object(request, required: ["id", "method", "url", "headers"])
            return ExpectedRequest(
                id: try StepFunStrict.text(fields["id"]),
                method: try StepFunStrict.text(fields["method"]),
                url: try StepFunStrict.text(fields["url"]),
                headers: try StepFunStrict.stringObject(fields["headers"])
            )
        }
    }
}

private enum StepFunFixtureError {
    static let invalidDefinition = ProviderError.invalidResponse(
        "The StepFun fixture definition is invalid or uses unsupported syntax."
    )
    static let invalidFixture = ProviderError.invalidResponse(
        "The StepFun conformance fixture is invalid or uses unsupported syntax."
    )
    static let invalidResponse = ProviderError.invalidResponse(
        "The provider sent a response Cupo could not read."
    )
}

private enum StepFunStrict {
    static func object(
        _ value: JSONValue?,
        required: Set<String>,
        optional: Set<String> = []
    ) throws -> [String: JSONValue] {
        guard let members = value?.objectValue else { throw StepFunFixtureError.invalidDefinition }
        let keys = Set(members.keys)
        guard required.isSubset(of: keys), keys.isSubset(of: required.union(optional)) else {
            throw StepFunFixtureError.invalidDefinition
        }
        return members
    }

    static func text(_ value: JSONValue?) throws -> String {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw StepFunFixtureError.invalidDefinition
        }
        return text
    }

    static func integer(_ value: JSONValue?) -> Int? {
        guard case .number(let number)? = value,
              number.isFinite,
              number == number.rounded(.towardZero),
              number >= -9_223_372_036_854_775_808.0,
              number < 9_223_372_036_854_775_808.0 else {
            return nil
        }
        return Int(number)
    }

    static func number(_ value: JSONValue) -> Double? {
        guard case .number(let number) = value, number.isFinite else { return nil }
        return number
    }

    static func boolean(_ value: JSONValue) -> Bool? {
        guard case .bool(let value) = value else { return nil }
        return value
    }

    static func array(_ value: JSONValue?) throws -> [JSONValue] {
        guard let values = value?.arrayValue else { throw StepFunFixtureError.invalidFixture }
        return values
    }

    static func stringArray(_ value: JSONValue?) throws -> [String] {
        try array(value).map { try text($0) }
    }

    static func stringObject(_ value: JSONValue?) throws -> [String: String] {
        guard let members = value?.objectValue else { throw StepFunFixtureError.invalidFixture }
        var result: [String: String] = [:]
        for (key, value) in members {
            guard !key.isEmpty else { throw StepFunFixtureError.invalidFixture }
            result[key] = try text(value)
        }
        return result
    }

    static func emptyArray(_ value: JSONValue?) throws -> Bool {
        guard let values = value?.arrayValue else { throw StepFunFixtureError.invalidDefinition }
        return values.isEmpty
    }

    static func emptyObject(_ value: JSONValue?) throws -> Bool {
        guard let members = value?.objectValue else { throw StepFunFixtureError.invalidFixture }
        return members.isEmpty
    }

    static func jsonData(_ value: JSONValue) throws -> Data {
        try JSONSerialization.data(withJSONObject: foundationValue(value), options: [.fragmentsAllowed, .sortedKeys])
    }

    static func lowercaseKeys(_ values: [String: String]) -> [String: String] {
        values.reduce(into: [:]) { $0[$1.key.lowercased()] = $1.value }
    }

    private static func foundationValue(_ value: JSONValue) -> Any {
        switch value {
        case .null:
            NSNull()
        case .bool(let value):
            value
        case .number(let value):
            value
        case .string(let value):
            value
        case .array(let values):
            values.map(foundationValue)
        case .object(let values):
            values.mapValues(foundationValue)
        }
    }
}
