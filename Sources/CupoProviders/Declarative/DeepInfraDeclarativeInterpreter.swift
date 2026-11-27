import Foundation
import CupoCore

/// Offline-only interpreter slice for the checked-in DeepInfra definition.
///
/// This type is intentionally not registered as a provider. It accepts only the fixed DeepInfra
/// GET definition and receives both its secret and HTTP client from the caller, so tests cannot
/// reach an account, keychain, environment variable, or live network.
struct DeepInfraDefinition: Sendable {
    struct Fact: Sendable, Equatable {
        var label: String
        var path: String
        var negate: Bool
    }

    struct Request: Sendable, Equatable {
        var id: String
        var url: URL
        var headerName: String
        var headerTemplate: String
    }

    var request: Request
    var facts: [Fact]

    static func parse(_ data: Data) throws -> DeepInfraDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw DeepInfraSliceError.invalidDefinition
        }

        let object = try DeepInfraStrict.object(
            root,
            required: [
                "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                "fallbackSymbol", "tintHex", "credentials", "requests", "windows", "facts",
            ]
        )
        guard DeepInfraStrict.integer(object["schema"]) == 1,
              try DeepInfraStrict.text(object["id"]) == "deepinfra",
              ["experimental", "verified"].contains(try DeepInfraStrict.text(object["status"])),
              !(try DeepInfraStrict.text(object["displayName"])).isEmpty,
              !(try DeepInfraStrict.text(object["vendor"])).isEmpty,
              !(try DeepInfraStrict.text(object["summary"])).isEmpty,
              Self.isHTTPSURL(try DeepInfraStrict.text(object["documentation"])),
              try DeepInfraStrict.text(object["fallbackSymbol"]) == "creditcard",
              try DeepInfraStrict.text(object["tintHex"]).range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else {
            throw DeepInfraSliceError.invalidDefinition
        }

        let credentials = try DeepInfraStrict.object(object["credentials"], required: ["secret", "settings"])
        let secretKeys = try DeepInfraStrict.object(
            credentials["secret"],
            required: ["label", "env"],
            optional: ["help"]
        )
        _ = try DeepInfraStrict.text(secretKeys["label"])
        guard try DeepInfraStrict.stringArray(secretKeys["env"]) == ["DEEPINFRA_API_KEY"],
              try DeepInfraStrict.emptyArray(credentials["settings"]) else {
            throw DeepInfraSliceError.invalidDefinition
        }
        if let help = secretKeys["help"] { _ = try DeepInfraStrict.text(help) }

        let requests = try DeepInfraStrict.array(object["requests"])
        guard requests.count == 1 else { throw DeepInfraSliceError.invalidDefinition }
        let request = try DeepInfraStrict.object(requests[0], required: ["id", "method", "url", "headers"])
        guard try DeepInfraStrict.text(request["id"]) == "checklist",
              try DeepInfraStrict.text(request["method"]) == "GET",
              try DeepInfraStrict.text(request["url"]) == "https://api.deepinfra.com/payment/checklist" else {
            throw DeepInfraSliceError.invalidDefinition
        }
        let headers = try DeepInfraStrict.stringObject(request["headers"])
        guard headers == ["Authorization": "Bearer {{secret}}"],
              let url = URL(string: "https://api.deepinfra.com/payment/checklist") else {
            throw DeepInfraSliceError.invalidDefinition
        }

        guard try DeepInfraStrict.emptyArray(object["windows"]) else {
            throw DeepInfraSliceError.invalidDefinition
        }
        let facts = try DeepInfraStrict.array(object["facts"]).map { value -> Fact in
            let fact = try DeepInfraStrict.object(value, required: ["label", "value", "style"])
            let source = try DeepInfraStrict.object(fact["value"], required: ["path"], optional: ["negate"])
            let path = try DeepInfraStrict.path(source["path"])
            let negate: Bool
            if let value = source["negate"] {
                guard let flag = value.boolValue else { throw DeepInfraSliceError.invalidDefinition }
                negate = flag
            } else {
                negate = false
            }
            guard try DeepInfraStrict.text(fact["style"]) == "number" else {
                throw DeepInfraSliceError.invalidDefinition
            }
            return Fact(label: try DeepInfraStrict.text(fact["label"]), path: path, negate: negate)
        }
        guard !facts.isEmpty else { throw DeepInfraSliceError.invalidDefinition }

        return DeepInfraDefinition(
            request: Request(
                id: "checklist",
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

struct DeepInfraFactReading: Sendable, Equatable {
    var label: String
    var value: String
}

struct DeepInfraReading: Sendable, Equatable {
    var facts: [DeepInfraFactReading]
}

enum DeepInfraInterpreter {
    static func read(
        definition: DeepInfraDefinition,
        secret: String,
        using http: any HTTPClient,
        now: Date = Date()
    ) async throws -> DeepInfraReading {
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
        case 429, 503:
            if let retryAfter = response.retryAfter(relativeTo: now) {
                throw ProviderError.rateLimited(retryAfter: retryAfter)
            }
            if response.status == 429 {
                throw ProviderError.rateLimited(retryAfter: nil)
            }
            throw ProviderError.network(NetworkMessages.connectionFailed)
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
            throw DeepInfraSliceError.invalidResponse
        }

        let facts = definition.facts.compactMap { fact -> DeepInfraFactReading? in
            guard let raw = Self.value(at: fact.path, in: payload),
                  let number = sourceNumber(raw, negate: fact.negate) else {
                return nil
            }
            guard let rendered = renderNumber(number) else { return nil }
            return DeepInfraFactReading(label: fact.label, value: rendered)
        }

        guard !facts.isEmpty else { throw DeepInfraSliceError.invalidResponse }
        return DeepInfraReading(facts: facts)
    }

    static func sourceNumber(_ value: JSONValue, negate: Bool = false) -> Double? {
        guard var number = value.doubleValue else { return nil }
        if negate { number = -number }
        return number.isFinite ? number : nil
    }

    /// The shared decimal formatter of the interpreter’s renderings. Its settings never change, and every reading renders
    /// a number on every fetch, so one formatter is made and reused instead of a new one per value.
    private static let numberFormatter: NumberFormatter = {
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
        return formatter
    }()

    static func renderNumber(_ value: Double) -> String? {
        guard value.isFinite else { return nil }
        return numberFormatter.string(from: NSNumber(value: value))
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

private enum DeepInfraSliceError {
    static let invalidDefinition = ProviderError.invalidResponse(
        "The DeepInfra declarative definition is invalid or uses unsupported syntax."
    )
    static let invalidResponse = ProviderError.invalidResponse(
        "The provider sent a response Cupo could not read."
    )
}

private enum DeepInfraStrict {
    static func object(
        _ value: JSONValue?,
        required: Set<String>,
        optional: Set<String> = []
    ) throws -> [String: JSONValue] {
        guard let members = value?.objectValue else { throw DeepInfraSliceError.invalidDefinition }
        let keys = Set(members.keys)
        guard required.isSubset(of: keys), keys.isSubset(of: required.union(optional)) else {
            throw DeepInfraSliceError.invalidDefinition
        }
        return members
    }

    static func text(_ value: JSONValue?) throws -> String {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DeepInfraSliceError.invalidDefinition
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

    static func array(_ value: JSONValue?) throws -> [JSONValue] {
        guard let values = value?.arrayValue else { throw DeepInfraSliceError.invalidDefinition }
        return values
    }

    static func stringArray(_ value: JSONValue?) throws -> [String] {
        try array(value).map { try text($0) }
    }

    static func stringObject(_ value: JSONValue?) throws -> [String: String] {
        guard let members = value?.objectValue else { throw DeepInfraSliceError.invalidDefinition }
        var result: [String: String] = [:]
        for (key, value) in members {
            guard !key.isEmpty else { throw DeepInfraSliceError.invalidDefinition }
            result[key] = try text(value)
        }
        return result
    }

    static func emptyArray(_ value: JSONValue?) throws -> Bool {
        try array(value).isEmpty
    }

    static func path(_ value: JSONValue?) throws -> String {
        let path = try text(value)
        let components = path.split(separator: ".", omittingEmptySubsequences: false)
        guard !components.isEmpty,
              components.allSatisfy({
                  $0.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil
              }) else {
            throw DeepInfraSliceError.invalidDefinition
        }
        return path
    }
}
