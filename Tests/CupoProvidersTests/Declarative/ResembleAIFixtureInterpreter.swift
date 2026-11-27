import Foundation
import CupoCore

/// Offline-only evaluator for the checked-in Resemble AI definition and conformance fixtures.
///
/// This file belongs to the test target. It accepts only the fixed wallet GET and a caller-supplied
/// marker secret; it is not registered with the app or command line.
struct ResembleAIDefinition: Sendable, Equatable {
    enum FactStyle: String, Sendable {
        case number
        case yesNo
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

    static func parse(_ data: Data) throws -> ResembleAIDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw ResembleAIFixtureError.invalidDefinition
        }

        let object = try ResembleAIStrict.object(
            root,
            required: [
                "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                "fallbackSymbol", "tintHex", "credentials", "requests", "windows", "facts",
            ]
        )
        guard ResembleAIStrict.integer(object["schema"]) == 1,
              try ResembleAIStrict.text(object["id"]) == "resemble-ai",
              try ResembleAIStrict.text(object["status"]) == "experimental",
              try ResembleAIStrict.text(object["displayName"]) == "Resemble AI",
              try ResembleAIStrict.text(object["vendor"]) == "Resemble AI",
              try ResembleAIStrict.text(object["summary"])
                == "Wallet balances of the team account, in dollars, and the low-balance flag of the wallet.",
              try ResembleAIStrict.text(object["documentation"])
                == "https://docs.resemble.ai/api-reference/billing-wallet/get-billing-wallet",
              try ResembleAIStrict.text(object["fallbackSymbol"]) == "speaker.wave.2",
              try ResembleAIStrict.text(object["tintHex"]) == "#9A3412" else {
            throw ResembleAIFixtureError.invalidDefinition
        }

        let credentials = try ResembleAIStrict.object(object["credentials"], required: ["secret", "settings"])
        let secret = try ResembleAIStrict.object(credentials["secret"], required: ["label", "env"], optional: ["help"])
        guard try ResembleAIStrict.text(secret["label"]) == "API key",
              try ResembleAIStrict.stringArray(secret["env"]) == ["RESEMBLE_API_KEY"],
              try ResembleAIStrict.emptyArray(credentials["settings"]) else {
            throw ResembleAIFixtureError.invalidDefinition
        }
        guard try ResembleAIStrict.text(secret["help"])
            == "API key from the API page of your Resemble account (app.resemble.ai/hub/api); its owner must be able to manage billing." else {
            throw ResembleAIFixtureError.invalidDefinition
        }

        let requests = try ResembleAIStrict.array(object["requests"])
        guard requests.count == 1 else { throw ResembleAIFixtureError.invalidDefinition }
        let requestFields = try ResembleAIStrict.object(
            requests[0],
            required: ["id", "method", "url", "headers"]
        )
        let expectedURL = "https://app.resemble.ai/billing/api/v1/wallet"
        guard try ResembleAIStrict.text(requestFields["id"]) == "wallet",
              try ResembleAIStrict.text(requestFields["method"]) == "GET",
              try ResembleAIStrict.text(requestFields["url"]) == expectedURL,
              try ResembleAIStrict.stringObject(requestFields["headers"]) == [
                "Authorization": "Bearer {{secret}}",
              ],
              let url = URL(string: expectedURL) else {
            throw ResembleAIFixtureError.invalidDefinition
        }
        guard try ResembleAIStrict.emptyArray(object["windows"]) else {
            throw ResembleAIFixtureError.invalidDefinition
        }

        let facts = try ResembleAIStrict.array(object["facts"]).map { value -> Fact in
            let fields = try ResembleAIStrict.object(value, required: ["label", "value", "style"])
            let source = try ResembleAIStrict.object(fields["value"], required: ["path"])
            guard let style = FactStyle(rawValue: try ResembleAIStrict.text(fields["style"])) else {
                throw ResembleAIFixtureError.invalidDefinition
            }
            return Fact(
                label: try ResembleAIStrict.text(fields["label"]),
                path: try ResembleAIStrict.text(source["path"]),
                style: style
            )
        }
        let supportedFacts = [
            Fact(label: "Total balance (dollars)", path: "wallet.balance_dollars", style: .number),
            Fact(label: "Cash balance (dollars)", path: "wallet.cash_balance_dollars", style: .number),
            Fact(label: "Promotional balance (dollars)", path: "wallet.promotional_balance_dollars", style: .number),
            Fact(label: "Lifetime consumed (dollars)", path: "wallet.lifetime_consumed_dollars", style: .number),
            Fact(label: "Low balance", path: "wallet.low_balance", style: .yesNo),
        ]
        guard facts == supportedFacts else { throw ResembleAIFixtureError.invalidDefinition }

        return ResembleAIDefinition(
            request: Request(
                id: "wallet",
                url: url,
                headerName: "Authorization",
                headerTemplate: "Bearer {{secret}}"
            ),
            facts: facts
        )
    }
}

struct ResembleAIFactReading: Sendable, Equatable {
    var label: String
    var value: String
}

struct ResembleAIReading: Sendable, Equatable {
    var facts: [ResembleAIFactReading]
}

enum ResembleAIInterpreter {
    static func read(
        definition: ResembleAIDefinition,
        secret: String,
        using http: any HTTPClient
    ) async throws -> ResembleAIReading {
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
            throw ProviderError.unavailable("Resemble AI has no usage available for this account.")
        }

        let payload: JSONValue
        do {
            payload = try JSONValue.parse(response.body)
        } catch {
            throw ResembleAIFixtureError.invalidResponse
        }

        let facts = definition.facts.compactMap { fact -> ResembleAIFactReading? in
            guard let raw = Self.value(at: fact.path, in: payload),
                  let rendered = Self.render(raw, style: fact.style) else {
                return nil
            }
            return ResembleAIFactReading(label: fact.label, value: rendered)
        }
        guard !facts.isEmpty else { throw ResembleAIFixtureError.invalidResponse }
        return ResembleAIReading(facts: facts)
    }

    static func render(_ value: JSONValue, style: ResembleAIDefinition.FactStyle) -> String? {
        switch style {
        case .number:
            let number: Double
            switch value {
            case .number(let jsonNumber):
                number = jsonNumber
            case .string(let numericText):
                guard numericText.range(
                    of: #"^[+-]?[0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$"#,
                    options: .regularExpression
                ) != nil,
                let parsed = Double(numericText) else {
                    return nil
                }
                number = parsed
            default:
                return nil
            }
            return renderNumber(number)
        case .yesNo:
            guard case .bool(let answer) = value else { return nil }
            return answer ? "Yes" : "No"
        }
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

struct ResembleAIFixture {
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
        case reading(facts: [ResembleAIFactReading])
    }

    var response: Response
    var expected: Expected
    var expectedRequests: [ExpectedRequest]?

    static func parse(_ data: Data) throws -> ResembleAIFixture {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw ResembleAIFixtureError.invalidFixture
        }
        let fields = try ResembleAIStrict.object(
            root,
            required: ["description", "now", "settings", "responses", "expect"],
            optional: ["expectRequests"],
            context: .fixture
        )
        _ = try ResembleAIStrict.text(fields["description"], context: .fixture)
        let now = try ResembleAIStrict.text(fields["now"], context: .fixture)
        guard isTimestamp(now) else { throw ResembleAIFixtureError.invalidFixture }
        guard try ResembleAIStrict.emptyObject(fields["settings"], context: .fixture) else {
            throw ResembleAIFixtureError.invalidFixture
        }
        guard let responses = fields["responses"]?.objectValue,
              responses.count == 1,
              let responseValue = responses["wallet"] else {
            throw ResembleAIFixtureError.invalidFixture
        }

        let responseFields = try ResembleAIStrict.object(
            responseValue,
            required: [],
            optional: ["status", "headers", "body", "bodyText", "transportError"],
            context: .fixture
        )
        let response: Response
        if let transportError = responseFields["transportError"] {
            guard ResembleAIStrict.boolean(transportError) == true,
                  Set(responseFields.keys) == ["transportError"] else {
                throw ResembleAIFixtureError.invalidFixture
            }
            response = Response(status: 0, headers: [:], body: Data(), transportError: true)
        } else {
            guard (responseFields["body"] != nil) != (responseFields["bodyText"] != nil),
                  let status = ResembleAIStrict.integer(responseFields["status"]),
                  (100...599).contains(status) else {
                throw ResembleAIFixtureError.invalidFixture
            }
            let headers = try responseFields["headers"].map {
                try ResembleAIStrict.stringObject($0, context: .fixture)
            } ?? [:]

            let body: Data
            if let bodyValue = responseFields["body"] {
                body = try ResembleAIStrict.jsonData(bodyValue)
            } else if let bodyText = responseFields["bodyText"]?.stringValue {
                body = Data(bodyText.utf8)
            } else {
                throw ResembleAIFixtureError.invalidFixture
            }
            response = Response(status: status, headers: ResembleAIStrict.lowercaseKeys(headers), body: body)
        }

        return ResembleAIFixture(
            response: response,
            expected: try parseExpected(fields["expect"]),
            expectedRequests: try parseExpectedRequests(fields["expectRequests"])
        )
    }

    private static func parseExpected(_ value: JSONValue?) throws -> Expected {
        guard let members = value?.objectValue else { throw ResembleAIFixtureError.invalidFixture }
        if let errorValue = members["error"] {
            let fields = try ResembleAIStrict.object(
                .object(members),
                required: ["error"],
                optional: ["retryAfterSeconds"],
                context: .fixture
            )
            let name = try ResembleAIStrict.text(errorValue, context: .fixture)
            guard ["needsAuthentication", "network", "invalidResponse", "rateLimited", "unavailable"].contains(name) else {
                throw ResembleAIFixtureError.invalidFixture
            }
            let retryAfter = fields["retryAfterSeconds"].flatMap(ResembleAIStrict.number)
            guard fields["retryAfterSeconds"] == nil || (
                retryAfter.map { $0 >= 0 && $0 <= HTTPResponse.maximumRetryAfter } == true
                    && name == "rateLimited"
            ) else {
                throw ResembleAIFixtureError.invalidFixture
            }
            return .error(name: name, retryAfterSeconds: retryAfter)
        }

        let fields = try ResembleAIStrict.object(
            .object(members),
            required: ["windows", "facts"],
            context: .fixture
        )
        guard try ResembleAIStrict.emptyArray(fields["windows"], context: .fixture) else {
            throw ResembleAIFixtureError.invalidFixture
        }
        let facts = try ResembleAIStrict.array(fields["facts"], context: .fixture).map { value in
            let fact = try ResembleAIStrict.object(value, required: ["label", "value"], context: .fixture)
            return ResembleAIFactReading(
                label: try ResembleAIStrict.text(fact["label"], context: .fixture),
                value: try ResembleAIStrict.text(fact["value"], context: .fixture)
            )
        }
        guard !facts.isEmpty else { throw ResembleAIFixtureError.invalidFixture }
        return .reading(facts: facts)
    }

    private static func parseExpectedRequests(_ value: JSONValue?) throws -> [ExpectedRequest]? {
        guard let value else { return nil }
        return try ResembleAIStrict.array(value, context: .fixture).map { request in
            let fields = try ResembleAIStrict.object(
                request,
                required: ["id", "method", "url", "headers"],
                context: .fixture
            )
            return ExpectedRequest(
                id: try ResembleAIStrict.text(fields["id"], context: .fixture),
                method: try ResembleAIStrict.text(fields["method"], context: .fixture),
                url: try ResembleAIStrict.text(fields["url"], context: .fixture),
                headers: try ResembleAIStrict.stringObject(fields["headers"], context: .fixture)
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

private enum ResembleAIFixtureError {
    static let invalidDefinition = ProviderError.invalidResponse(
        "The Resemble AI fixture definition is invalid or uses unsupported syntax."
    )
    static let invalidFixture = ProviderError.invalidResponse(
        "The Resemble AI conformance fixture is invalid or uses unsupported syntax."
    )
    static let invalidResponse = ProviderError.invalidResponse(
        "The provider sent a response Cupo could not read."
    )
}

private enum ResembleAIStrict {
    enum Context {
        case definition
        case fixture
    }

    private static func error(_ context: Context) -> ProviderError {
        switch context {
        case .definition: ResembleAIFixtureError.invalidDefinition
        case .fixture: ResembleAIFixtureError.invalidFixture
        }
    }

    static func object(
        _ value: JSONValue?,
        required: Set<String>,
        optional: Set<String> = [],
        context: Context = .definition
    ) throws -> [String: JSONValue] {
        guard let members = value?.objectValue else { throw error(context) }
        let keys = Set(members.keys)
        guard required.isSubset(of: keys), keys.isSubset(of: required.union(optional)) else {
            throw error(context)
        }
        return members
    }

    static func text(_ value: JSONValue?, context: Context = .definition) throws -> String {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw error(context)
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
        guard case .bool(let boolean) = value else { return nil }
        return boolean
    }

    static func array(_ value: JSONValue?, context: Context = .definition) throws -> [JSONValue] {
        guard let values = value?.arrayValue else { throw error(context) }
        return values
    }

    static func stringArray(_ value: JSONValue?) throws -> [String] {
        try array(value).map { try text($0) }
    }

    static func stringObject(_ value: JSONValue?, context: Context = .definition) throws -> [String: String] {
        guard let members = value?.objectValue else { throw error(context) }
        var result: [String: String] = [:]
        for (key, value) in members {
            guard !key.isEmpty else { throw error(context) }
            result[key] = try text(value, context: context)
        }
        return result
    }

    static func emptyArray(_ value: JSONValue?, context: Context = .definition) throws -> Bool {
        guard let values = value?.arrayValue else { throw error(context) }
        return values.isEmpty
    }

    static func emptyObject(_ value: JSONValue?, context: Context) throws -> Bool {
        guard let members = value?.objectValue else { throw error(context) }
        return members.isEmpty
    }

    static func jsonData(_ value: JSONValue) throws -> Data {
        do {
            return try JSONSerialization.data(withJSONObject: foundationValue(value), options: [.fragmentsAllowed, .sortedKeys])
        } catch {
            throw ResembleAIFixtureError.invalidFixture
        }
    }

    static func lowercaseKeys(_ values: [String: String]) -> [String: String] {
        values.reduce(into: [:]) { $0[$1.key.lowercased()] = $1.value }
    }

    private static func foundationValue(_ value: JSONValue) -> Any {
        switch value {
        case .null: NSNull()
        case .bool(let value): value
        case .number(let value): value
        case .string(let value): value
        case .array(let values): values.map(foundationValue)
        case .object(let values): values.mapValues(foundationValue)
        }
    }
}
