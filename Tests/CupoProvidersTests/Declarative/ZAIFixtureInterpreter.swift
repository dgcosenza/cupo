import Foundation
import CupoCore

/// Offline-only evaluator for the checked-in Z.AI GLM Coding Plan definition and fixtures.
/// This file belongs to the test target and receives a synthetic secret and fake HTTP client.
struct ZAIDefinition: Sendable, Equatable {
    struct Request: Sendable, Equatable {
        var id: String
        var url: URL
        var headers: [String: String]
    }

    struct Window: Sendable, Equatable {
        var id: String
        var title: String
        var kind: String
        var percentPath: String
        var note: String
    }

    var request: Request
    var window: Window

    static func parse(_ data: Data) throws -> ZAIDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw ZAIFixtureError.invalidDefinition
        }

        do {
            return try parseRoot(root)
        } catch {
            throw ZAIFixtureError.invalidDefinition
        }
    }

    private static func parseRoot(_ root: JSONValue) throws -> ZAIDefinition {
        let object = try ZAIStrict.object(
            root,
            required: [
                "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                "fallbackSymbol", "tintHex", "credentials", "requests", "windows", "facts",
            ]
        )
        guard ZAIStrict.integer(object["schema"]) == 1,
              try ZAIStrict.text(object["id"]) == "zai",
              try ZAIStrict.text(object["displayName"]) == "Z.AI GLM Coding Plan",
              try ZAIStrict.text(object["vendor"]) == "Z.AI",
              try ZAIStrict.text(object["summary"])
                == "Token usage of a personal GLM Coding Plan in the current five-hour window.",
              try ZAIStrict.text(object["status"]) == "experimental",
              try ZAIStrict.text(object["documentation"])
                == "https://github.com/zai-org/zai-coding-plugins/blob/main/plugins/glm-plan-usage/skills/usage-query-skill/scripts/query-usage.mjs",
              try ZAIStrict.text(object["fallbackSymbol"]) == "sparkles",
              try ZAIStrict.text(object["tintHex"]) == "#4F46E5" else {
            throw ZAIFixtureError.invalidDefinition
        }

        let credentials = try ZAIStrict.object(object["credentials"], required: ["secret", "settings"])
        let secret = try ZAIStrict.object(credentials["secret"], required: ["label", "env", "help"])
        guard try ZAIStrict.text(secret["label"]) == "API key",
              try ZAIStrict.stringArray(secret["env"]).isEmpty,
              try ZAIStrict.text(secret["help"])
                == "Create it under Individual Coding Plan > Plan Overview at https://z.ai/manage-apikey/apikey-list; a Team Plan member uses the key from Team Coding Plan > My Plan.",
              try ZAIStrict.emptyArray(credentials["settings"]) else {
            throw ZAIFixtureError.invalidDefinition
        }

        let requests = try ZAIStrict.array(object["requests"])
        guard requests.count == 1 else { throw ZAIFixtureError.invalidDefinition }
        let requestFields = try ZAIStrict.object(
            requests[0],
            required: ["id", "method", "url", "headers"]
        )
        let endpoint = "https://api.z.ai/api/monitor/usage/quota/limit"
        let expectedHeaders = [
            "Authorization": "{{secret}}",
            "Accept-Language": "en-US,en",
            "Content-Type": "application/json",
        ]
        guard try ZAIStrict.text(requestFields["id"]) == "quotaLimit",
              try ZAIStrict.text(requestFields["method"]) == "GET",
              try ZAIStrict.text(requestFields["url"]) == endpoint,
              try ZAIStrict.stringObject(requestFields["headers"]) == expectedHeaders,
              let url = URL(string: endpoint) else {
            throw ZAIFixtureError.invalidDefinition
        }

        let windows = try ZAIStrict.array(object["windows"])
        guard windows.count == 1 else { throw ZAIFixtureError.invalidDefinition }
        let windowFields = try ZAIStrict.object(
            windows[0],
            required: ["id", "title", "kind", "percentUsed", "note"]
        )
        let percent = try ZAIStrict.object(windowFields["percentUsed"], required: ["path"])
        let window = Window(
            id: try ZAIStrict.text(windowFields["id"]),
            title: try ZAIStrict.text(windowFields["title"]),
            kind: try ZAIStrict.text(windowFields["kind"]),
            percentPath: try ZAIStrict.text(percent["path"]),
            note: try ZAIStrict.text(windowFields["note"])
        )
        guard window == Window(
            id: "fiveHour",
            title: "5-hour token usage",
            kind: "fiveHour",
            percentPath: "data.limits[type=TOKENS_LIMIT].percentage",
            note: "Token usage in the current five-hour window."
        ),
        try ZAIStrict.emptyArray(object["facts"]) else {
            throw ZAIFixtureError.invalidDefinition
        }

        return ZAIDefinition(
            request: Request(id: "quotaLimit", url: url, headers: expectedHeaders),
            window: window
        )
    }
}

struct ZAIWindowReading: Sendable, Equatable {
    var id: String
    var title: String
    var kind: String
    var usedFraction: Double
    var resetsAt: String?
    var durationSeconds: Int
    var note: String
}

struct ZAIReading: Sendable, Equatable {
    var windows: [ZAIWindowReading]
}

enum ZAIInterpreter {
    static func read(
        definition: ZAIDefinition,
        secret: String,
        using http: any HTTPClient
    ) async throws -> ZAIReading {
        guard !secret.isEmpty else {
            throw ProviderError.needsAuthentication("Check the Z.AI API key.")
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
            throw ProviderError.needsAuthentication("Check the Z.AI API key.")
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter)
        case 500..<600:
            throw ProviderError.network(NetworkMessages.connectionFailed)
        case 200:
            break
        default:
            throw ProviderError.unavailable("Z.AI token usage is unavailable.")
        }

        let payload: JSONValue
        do {
            payload = try JSONValue.parse(response.body)
        } catch {
            throw ZAIFixtureError.invalidResponse
        }

        guard let percent = Self.percentage(at: definition.window.percentPath, in: payload) else {
            throw ZAIFixtureError.invalidResponse
        }
        let usedFraction = min(1, max(0, percent / 100))
        return ZAIReading(windows: [
            ZAIWindowReading(
                id: definition.window.id,
                title: definition.window.title,
                kind: definition.window.kind,
                usedFraction: usedFraction,
                resetsAt: nil,
                durationSeconds: 18_000,
                note: definition.window.note
            ),
        ])
    }

    private static func percentage(at path: String, in root: JSONValue) -> Double? {
        guard path == "data.limits[type=TOKENS_LIMIT].percentage",
              let data = root.objectValue?["data"]?.objectValue,
              let limits = data["limits"]?.arrayValue,
              let firstMatch = limits.first(where: {
                  $0.objectValue?["type"]?.stringValue == "TOKENS_LIMIT"
              }),
              let rawPercentage = firstMatch.objectValue?["percentage"] else {
            return nil
        }
        return rawPercentage.doubleValue
    }
}

struct ZAIFixture {
    struct Response: Sendable {
        var status: Int
        var headers: [String: String]
        var body: Data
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
        case reading(windows: [ZAIWindowReading])
    }

    var response: Response
    var expected: Expected
    var expectedRequests: [ExpectedRequest]?

    static func parse(_ data: Data) throws -> ZAIFixture {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw ZAIFixtureError.invalidFixture
        }
        let fields = try ZAIStrict.object(
            root,
            required: ["description", "now", "settings", "responses", "expect"],
            optional: ["expectRequests"]
        )
        _ = try ZAIStrict.text(fields["description"])
        guard Self.isTimestamp(try ZAIStrict.text(fields["now"])),
              try ZAIStrict.emptyObject(fields["settings"]) else {
            throw ZAIFixtureError.invalidFixture
        }
        guard let responses = fields["responses"]?.objectValue,
              responses.count == 1,
              let responseValue = responses["quotaLimit"] else {
            throw ZAIFixtureError.invalidFixture
        }

        let responseFields = try ZAIStrict.object(
            responseValue,
            required: [],
            optional: ["status", "headers", "body", "bodyText", "transportError"]
        )
        let response: Response
        if let transportError = responseFields["transportError"] {
            guard ZAIStrict.boolean(transportError) == true,
                  Set(responseFields.keys) == ["transportError"] else {
                throw ZAIFixtureError.invalidFixture
            }
            response = Response(status: 0, headers: [:], body: Data(), transportError: true)
        } else {
            guard (responseFields["body"] != nil) != (responseFields["bodyText"] != nil),
                  let status = ZAIStrict.integer(responseFields["status"]),
                  (100...599).contains(status) else {
                throw ZAIFixtureError.invalidFixture
            }

            let rawHeaders = try responseFields["headers"].map(ZAIStrict.stringObject) ?? [:]
            var headers: [String: String] = [:]
            for (name, value) in rawHeaders {
                let normalized = name.lowercased()
                guard headers[normalized] == nil else { throw ZAIFixtureError.invalidFixture }
                headers[normalized] = value
            }

            let body: Data
            if let json = responseFields["body"] {
                body = try ZAIStrict.jsonData(json)
            } else if let text = responseFields["bodyText"]?.stringValue {
                body = Data(text.utf8)
            } else {
                throw ZAIFixtureError.invalidFixture
            }
            response = Response(status: status, headers: headers, body: body, transportError: false)
        }

        return ZAIFixture(
            response: response,
            expected: try Self.parseExpected(fields["expect"]),
            expectedRequests: try Self.parseExpectedRequests(fields)
        )
    }

    private static func parseExpected(_ value: JSONValue?) throws -> Expected {
        guard let members = value?.objectValue else { throw ZAIFixtureError.invalidFixture }
        if let errorValue = members["error"] {
            let fields = try ZAIStrict.object(
                .object(members),
                required: ["error"],
                optional: ["retryAfterSeconds"]
            )
            let name = try ZAIStrict.text(errorValue)
            guard ["needsAuthentication", "rateLimited", "network", "unavailable", "invalidResponse"]
                .contains(name) else {
                throw ZAIFixtureError.invalidFixture
            }

            let retryAfter: Double?
            if members.keys.contains("retryAfterSeconds") {
                guard name == "rateLimited",
                      let seconds = ZAIStrict.number(fields["retryAfterSeconds"]),
                      HTTPResponse.sanitizedRetryAfter(seconds) != nil else {
                    throw ZAIFixtureError.invalidFixture
                }
                retryAfter = seconds
            } else {
                retryAfter = nil
            }
            return .error(name: name, retryAfterSeconds: retryAfter)
        }

        let fields = try ZAIStrict.object(.object(members), required: ["windows", "facts"])
        let facts = try ZAIStrict.array(fields["facts"])
        guard facts.isEmpty else { throw ZAIFixtureError.invalidFixture }
        let windows = try ZAIStrict.array(fields["windows"]).map { value -> ZAIWindowReading in
            let window = try ZAIStrict.object(
                value,
                required: ["id", "title", "kind", "usedFraction", "resetsAt", "durationSeconds", "note"]
            )
            guard window["resetsAt"]?.isNull == true,
                  let usedFraction = ZAIStrict.number(window["usedFraction"]),
                  (0...1).contains(usedFraction),
                  let durationSeconds = ZAIStrict.integer(window["durationSeconds"]) else {
                throw ZAIFixtureError.invalidFixture
            }
            return ZAIWindowReading(
                id: try ZAIStrict.text(window["id"]),
                title: try ZAIStrict.text(window["title"]),
                kind: try ZAIStrict.text(window["kind"]),
                usedFraction: usedFraction,
                resetsAt: nil,
                durationSeconds: durationSeconds,
                note: try ZAIStrict.text(window["note"])
            )
        }
        guard !windows.isEmpty else { throw ZAIFixtureError.invalidFixture }
        return .reading(windows: windows)
    }

    private static func parseExpectedRequests(_ root: [String: JSONValue]) throws -> [ExpectedRequest]? {
        guard root.keys.contains("expectRequests") else { return nil }
        return try ZAIStrict.array(root["expectRequests"]).map { value in
            let request = try ZAIStrict.object(value, required: ["id", "method", "url", "headers"])
            return ExpectedRequest(
                id: try ZAIStrict.text(request["id"]),
                method: try ZAIStrict.text(request["method"]),
                url: try ZAIStrict.text(request["url"]),
                headers: try ZAIStrict.stringObject(request["headers"])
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

private enum ZAIFixtureError {
    static let invalidDefinition = ProviderError.invalidResponse(
        "The Z.AI fixture definition is invalid or uses unsupported syntax."
    )
    static let invalidFixture = ProviderError.invalidResponse(
        "The Z.AI conformance fixture is invalid or uses unsupported syntax."
    )
    static let invalidResponse = ProviderError.invalidResponse("The provider sent a response Cupo could not read.")
}

private enum ZAIStrict {
    static func object(
        _ value: JSONValue?,
        required: Set<String>,
        optional: Set<String> = []
    ) throws -> [String: JSONValue] {
        guard let members = value?.objectValue else { throw ZAIFixtureError.invalidFixture }
        let keys = Set(members.keys)
        guard required.isSubset(of: keys), keys.isSubset(of: required.union(optional)) else {
            throw ZAIFixtureError.invalidFixture
        }
        return members
    }

    static func text(_ value: JSONValue?) throws -> String {
        guard let text = value?.nonBlankText else { throw ZAIFixtureError.invalidFixture }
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

    static func number(_ value: JSONValue?) -> Double? {
        guard case .number(let number)? = value, number.isFinite else { return nil }
        return number
    }

    static func boolean(_ value: JSONValue) -> Bool? {
        guard case .bool(let boolean) = value else { return nil }
        return boolean
    }

    static func array(_ value: JSONValue?) throws -> [JSONValue] {
        guard let values = value?.arrayValue else { throw ZAIFixtureError.invalidFixture }
        return values
    }

    static func stringArray(_ value: JSONValue?) throws -> [String] {
        try array(value).map { try text($0) }
    }

    static func stringObject(_ value: JSONValue?) throws -> [String: String] {
        guard let members = value?.objectValue else { throw ZAIFixtureError.invalidFixture }
        var result: [String: String] = [:]
        for (name, value) in members {
            guard !name.isEmpty else { throw ZAIFixtureError.invalidFixture }
            result[name] = try text(value)
        }
        return result
    }

    static func emptyArray(_ value: JSONValue?) throws -> Bool {
        try array(value).isEmpty
    }

    static func emptyObject(_ value: JSONValue?) throws -> Bool {
        guard let members = value?.objectValue else { throw ZAIFixtureError.invalidFixture }
        return members.isEmpty
    }

    static func jsonData(_ value: JSONValue) throws -> Data {
        func foundationValue(_ value: JSONValue) -> Any {
            switch value {
            case .null:
                NSNull()
            case .bool(let boolean):
                boolean
            case .number(let number):
                number
            case .string(let string):
                string
            case .array(let values):
                values.map(foundationValue)
            case .object(let members):
                members.mapValues(foundationValue)
            }
        }
        do {
            return try JSONSerialization.data(
                withJSONObject: foundationValue(value),
                options: [.fragmentsAllowed, .sortedKeys]
            )
        } catch {
            throw ZAIFixtureError.invalidFixture
        }
    }
}
