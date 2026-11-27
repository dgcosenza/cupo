import Foundation
import CupoCore
@testable import CupoProviders

struct DeepInfraFixture: Sendable {
    struct Response: Sendable {
        var transportError: Bool
        var status: Int?
        var headers: [String: String]
        var body: Data?
    }

    struct ExpectedRequest: Sendable, Equatable {
        var id: String
        var method: String
        var url: String
        var headers: [String: String]
    }

    enum Expected: Sendable {
        case error(name: String, retryAfter: Double?)
        case reading(facts: [DeepInfraFactReading])
    }

    var response: Response
    var expected: Expected
    var expectedRequests: [ExpectedRequest]?

    static func parse(_ data: Data, requestID: String) throws -> DeepInfraFixture {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw invalidFixture
        }

        let object = try fields(
            root,
            required: ["description", "now", "settings", "responses", "expect"],
            optional: ["expectRequests"]
        )
        _ = try text(object["description"])
        let now = try text(object["now"])
        guard now.hasSuffix("Z"), ISO8601DateFormatter().date(from: now) != nil,
              try emptyObject(object["settings"]) else {
            throw invalidFixture
        }

        let responses = try fields(object["responses"], required: [requestID])
        let responseObject = try objectValue(responses[requestID])
        let response: Response
        if Set(responseObject.keys) == ["transportError"] {
            guard responseObject["transportError"]?.boolValue == true else { throw invalidFixture }
            response = Response(transportError: true, status: nil, headers: [:], body: nil)
        } else {
            let responseFields = try fields(
                .object(responseObject),
                required: ["status"],
                optional: ["headers", "body", "bodyText"]
            )
            guard (responseFields["body"] == nil) != (responseFields["bodyText"] == nil),
                  let status = integer(responseFields["status"]), (100...599).contains(status) else {
                throw invalidFixture
            }
            var headers: [String: String] = [:]
            if let value = responseFields["headers"] {
                headers = try stringObject(value).reduce(into: [:]) { result, item in
                    let name = item.key.lowercased()
                    guard headersHaveNoDuplicate(name, in: result) else { throw invalidFixture }
                    result[name] = item.value
                }
            }
            let body: Data
            if let value = responseFields["body"] {
                body = try jsonData(value)
            } else if let value = responseFields["bodyText"]?.stringValue {
                body = Data(value.utf8)
            } else {
                throw invalidFixture
            }
            response = Response(transportError: false, status: status, headers: headers, body: body)
        }

        return DeepInfraFixture(
            response: response,
            expected: try parseExpected(object["expect"]),
            expectedRequests: try parseExpectedRequests(object["expectRequests"])
        )
    }

    private static func parseExpected(_ value: JSONValue?) throws -> Expected {
        let object = try objectValue(value)
        if let errorValue = object["error"] {
            let fields = try fields(.object(object), required: ["error"], optional: ["retryAfterSeconds"])
            guard let name = errorValue.stringValue,
                  ["needsAuthentication", "rateLimited", "network", "unavailable", "invalidResponse"].contains(name) else {
                throw invalidFixture
            }
            let retry: Double?
            if let retryValue = fields["retryAfterSeconds"] {
                guard name == "rateLimited",
                      let number = decimal(retryValue),
                      HTTPResponse.sanitizedRetryAfter(number) != nil else {
                    throw invalidFixture
                }
                retry = number
            } else {
                retry = nil
            }
            return .error(name: name, retryAfter: retry)
        }

        let expectedFields = try fields(.object(object), required: ["plan", "windows", "facts"])
        guard expectedFields["plan"]?.isNull == true,
              try array(expectedFields["windows"]).isEmpty else {
            throw invalidFixture
        }
        let facts = try array(expectedFields["facts"]).map { value -> DeepInfraFactReading in
            let fact = try fields(value, required: ["label", "value"])
            return DeepInfraFactReading(label: try text(fact["label"]), value: try text(fact["value"]))
        }
        guard !facts.isEmpty else { throw invalidFixture }
        return .reading(facts: facts)
    }

    private static func parseExpectedRequests(_ value: JSONValue?) throws -> [ExpectedRequest]? {
        guard let value else { return nil }
        return try array(value).map { request in
            let fields = try fields(request, required: ["id", "method", "url", "headers"])
            guard let rawHeaders = fields["headers"] else { throw invalidFixture }
            let headers = try stringObject(rawHeaders)
            guard fields.count == 4 else { throw invalidFixture }
            return ExpectedRequest(
                id: try text(fields["id"]),
                method: try text(fields["method"]),
                url: try text(fields["url"]),
                headers: headers
            )
        }
    }

    private static func fields(
        _ value: JSONValue?,
        required: Set<String>,
        optional: Set<String> = []
    ) throws -> [String: JSONValue] {
        guard let members = value?.objectValue else { throw invalidFixture }
        let keys = Set(members.keys)
        guard required.isSubset(of: keys), keys.isSubset(of: required.union(optional)) else {
            throw invalidFixture
        }
        return members
    }

    private static func objectValue(_ value: JSONValue?) throws -> [String: JSONValue] {
        guard let object = value?.objectValue else { throw invalidFixture }
        return object
    }

    private static func array(_ value: JSONValue?) throws -> [JSONValue] {
        guard let array = value?.arrayValue else { throw invalidFixture }
        return array
    }

    private static func text(_ value: JSONValue?) throws -> String {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw invalidFixture
        }
        return text
    }

    private static func integer(_ value: JSONValue?) -> Int? {
        guard case .number(let number)? = value,
              number.isFinite,
              number == number.rounded(.towardZero),
              number >= -9_223_372_036_854_775_808.0,
              number < 9_223_372_036_854_775_808.0 else {
            return nil
        }
        return Int(number)
    }

    private static func decimal(_ value: JSONValue?) -> Double? {
        guard case .number(let number)? = value, number.isFinite else { return nil }
        return number
    }

    private static func stringObject(_ value: JSONValue) throws -> [String: String] {
        guard let members = value.objectValue else { throw invalidFixture }
        var result: [String: String] = [:]
        for (key, value) in members {
            guard !key.isEmpty else { throw invalidFixture }
            result[key] = try text(value)
        }
        return result
    }

    private static func emptyObject(_ value: JSONValue?) throws -> Bool {
        guard let object = value?.objectValue else { throw invalidFixture }
        return object.isEmpty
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

    private static func headersHaveNoDuplicate(_ name: String, in headers: [String: String]) -> Bool {
        headers[name] == nil
    }

    private static var invalidFixture: ProviderError {
        .invalidResponse("The DeepInfra conformance fixture is invalid.")
    }
}
