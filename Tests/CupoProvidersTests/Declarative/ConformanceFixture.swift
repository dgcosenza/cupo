import Foundation
import CupoCore

/// Generic conformance fixture used by `DeclarativeProviderConformanceTests`.
///
/// This is intentionally small and only supports the schema-1 conformance fixtures shipped in
/// `providers/conformance/<id>/*.json`.
struct ConformanceFixture: Sendable {
    struct Response: Sendable {
        var status: Int
        var headers: [String: String]
        var body: Data
        var transportError: Bool
    }

    enum Expect: Sendable {
        case error(name: String, retryAfterSeconds: Double?)
        case reading(Reading)
    }

    struct Reading: Sendable {
        var plan: String?
        var windows: [ExpectedWindow]?
        var facts: [ExpectedFact]?
    }

    struct ExpectedWindow: Sendable {
        var id: String
        var title: String
        var kind: String?
        var usedFraction: Double
        var resetsAt: Date?
        var durationSeconds: Int?
        var note: String?
        var group: String?
    }

    struct ExpectedFact: Sendable {
        var label: String
        var value: String
    }

    var description: String
    var now: Date
    var settings: [String: String]
    var responses: [String: Response]
    var expect: Expect
    var expectRequests: [ExpectedRequest]?

    static func parse(_ data: Data) throws -> ConformanceFixture {
        let root = try JSONValue.parse(data)
        guard let object = root.objectValue else { throw invalid }
        let description = try string(object["description"], field: "description")
        let nowText = try string(object["now"], field: "now")
        guard let now = parseISO8601(nowText) else { throw invalid }
        let settings = try stringMap(object["settings"], field: "settings")
        let responses = try parseResponses(object["responses"])
        let expect = try parseExpect(object["expect"])
        let expectRequests = try parseExpectRequests(object["expectRequests"])
        return ConformanceFixture(
            description: description,
            now: now,
            settings: settings,
            responses: responses,
            expect: expect,
            expectRequests: expectRequests
        )
    }

    private static func parseResponses(_ value: JSONValue?) throws -> [String: Response] {
        guard let members = value?.objectValue else { throw invalid }
        var result: [String: Response] = [:]
        for (id, raw) in members {
            guard let obj = raw.objectValue else { throw invalid }
            if obj["transportError"]?.boolValue == true {
                result[id] = Response(status: 0, headers: [:], body: Data(), transportError: true)
                continue
            }
            let status = obj["status"]?.intValue ?? Int(obj["status"]?.doubleValue ?? .nan)
            guard (100...599).contains(status) else { throw invalid }
            let headers = try stringMap(obj["headers"], field: "headers", allowMissing: true).reduce(into: [String: String]()) { out, pair in
                out[pair.key.lowercased()] = pair.value
            }
            let body: Data
            if let bodyValue = obj["body"] {
                body = try jsonData(bodyValue)
            } else if let text = obj["bodyText"]?.stringValue {
                body = Data(text.utf8)
            } else {
                body = Data()
            }
            result[id] = Response(status: status, headers: headers, body: body, transportError: false)
        }
        return result
    }

    private static func parseExpect(_ value: JSONValue?) throws -> Expect {
        guard let members = value?.objectValue else { throw invalid }
        if let errorName = members["error"]?.stringValue {
            let retryAfter = members["retryAfterSeconds"]?.doubleValue
            return .error(name: errorName, retryAfterSeconds: retryAfter)
        }

        let plan: String?
        if let planValue = members["plan"] {
            if planValue.isNull { plan = nil }
            else if let text = planValue.stringValue { plan = text }
            else { throw invalid }
        } else {
            plan = nil
        }

        let windows: [ExpectedWindow]?
        if let windowsValue = members["windows"] {
            guard let array = windowsValue.arrayValue else { throw invalid }
            windows = try array.map(parseExpectedWindow)
        } else {
            windows = nil
        }

        let facts: [ExpectedFact]?
        if let factsValue = members["facts"] {
            guard let array = factsValue.arrayValue else { throw invalid }
            facts = try array.map { value in
                guard let obj = value.objectValue else { throw invalid }
                return ExpectedFact(
                    label: try string(obj["label"], field: "facts.label"),
                    value: try string(obj["value"], field: "facts.value")
                )
            }
        } else {
            facts = nil
        }

        return .reading(Reading(plan: plan, windows: windows, facts: facts))
    }

    private static func parseExpectedWindow(_ value: JSONValue) throws -> ExpectedWindow {
        guard let obj = value.objectValue else { throw invalid }
        let kind: String?
        if let kindValue = obj["kind"] {
            if kindValue.isNull { kind = nil }
            else if let text = kindValue.stringValue { kind = text }
            else { throw invalid }
        } else {
            kind = nil
        }
        let resetsAt: Date?
        if let resetsValue = obj["resetsAt"] {
            if resetsValue.isNull { resetsAt = nil }
            else if let text = resetsValue.stringValue, let date = parseISO8601(text) { resetsAt = date }
            else { throw invalid }
        } else {
            resetsAt = nil
        }
        let durationSeconds: Int?
        if let durationValue = obj["durationSeconds"] {
            if durationValue.isNull { durationSeconds = nil }
            else if let n = durationValue.intValue { durationSeconds = n }
            else if let n = durationValue.doubleValue, n.isFinite { durationSeconds = Int(n) }
            else { throw invalid }
        } else {
            durationSeconds = nil
        }
        let note: String?
        if let noteValue = obj["note"] {
            if noteValue.isNull { note = nil }
            else if let text = noteValue.stringValue { note = text }
            else { throw invalid }
        } else {
            note = nil
        }
        let group: String?
        if let groupValue = obj["group"] {
            if groupValue.isNull { group = nil }
            else if let text = groupValue.stringValue { group = text }
            else { throw invalid }
        } else {
            group = nil
        }
        guard let usedFraction = obj["usedFraction"]?.doubleValue else { throw invalid }
        return ExpectedWindow(
            id: try string(obj["id"], field: "window.id"),
            title: try string(obj["title"], field: "window.title"),
            kind: kind,
            usedFraction: usedFraction,
            resetsAt: resetsAt,
            durationSeconds: durationSeconds,
            note: note,
            group: group
        )
    }

    private static func parseExpectRequests(_ value: JSONValue?) throws -> [ExpectedRequest]? {
        guard let value else { return nil }
        if value.isNull { return nil }
        guard let array = value.arrayValue else { throw invalid }
        return try array.map { value in
            guard let obj = value.objectValue else { throw invalid }
            let headers = try stringMap(obj["headers"], field: "expectRequests.headers", allowMissing: true)
            let body: String?
            if let bodyValue = obj["body"] {
                if bodyValue.isNull { body = nil }
                else if let text = bodyValue.stringValue { body = text }
                else { body = String(decoding: try jsonData(bodyValue), as: UTF8.self) }
            } else {
                body = nil
            }
            return ExpectedRequest(
                method: try string(obj["method"], field: "expectRequests.method"),
                url: try string(obj["url"], field: "expectRequests.url"),
                headers: headers,
                body: body
            )
        }
    }

    private static func string(_ value: JSONValue?, field: String) throws -> String {
        guard let text = value?.stringValue else { throw invalid }
        return text
    }

    private static func stringMap(_ value: JSONValue?, field: String, allowMissing: Bool = false) throws -> [String: String] {
        guard let value else {
            if allowMissing { return [:] }
            throw invalid
        }
        if value.isNull {
            if allowMissing { return [:] }
            throw invalid
        }
        guard let members = value.objectValue else { throw invalid }
        var result: [String: String] = [:]
        for (key, raw) in members {
            guard let text = raw.stringValue else { throw invalid }
            result[key] = text
        }
        return result
    }

    private static func jsonData(_ value: JSONValue) throws -> Data {
        let object = jsonObject(value)
        if JSONSerialization.isValidJSONObject(object) {
            return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        }
        // Fragment: wrap in array, serialize, strip [ and ].
        let wrapped = try JSONSerialization.data(withJSONObject: [object], options: [.sortedKeys, .withoutEscapingSlashes])
        return Data(wrapped.dropFirst().dropLast())
    }

    private static func jsonObject(_ value: JSONValue) -> Any {
        switch value {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n): return n
        case .string(let s): return s
        case .array(let a): return a.map(jsonObject)
        case .object(let o): return o.mapValues(jsonObject)
        }
    }

    private static func parseISO8601(_ text: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }

    private static var invalid: ProviderError {
        ProviderError.invalidResponse("Invalid declarative conformance fixture.")
    }
}

struct ExpectedRequest: Sendable, Equatable {
    var method: String
    var url: String
    var headers: [String: String]
    var body: String?
}
