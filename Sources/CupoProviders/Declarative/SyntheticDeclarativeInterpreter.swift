import Foundation
import CupoCore

/// The part of schema 1 needed to interpret `providers/definitions/synthetic.json`.
///
/// This deliberately rejects other definition syntax. The first Swift vertical slice can therefore
/// exercise a real checked-in definition and its conformance corpus without registering it as an app
/// provider or silently treating unsupported schema features as if they worked.
struct DeclarativeProviderDefinition: Sendable, Equatable {
    struct Request: Sendable, Equatable {
        var id: String
        var method: String
        var url: URL
        var headerName: String
        var headerTemplate: String
    }

    struct Window: Sendable, Equatable {
        var id: String
        var title: String
        var usedPath: String
        var limitPath: String
        var noteTemplate: String
    }

    struct Fact: Sendable, Equatable {
        var label: String
        var valuePath: String
    }

    var id: String
    var displayName: String
    var vendor: String
    var summary: String
    var status: String
    var documentation: URL
    var fallbackSymbol: String
    var tintHex: String
    var secretLabel: String
    var secretEnvironmentNames: [String]
    var request: Request
    var windows: [Window]
    var facts: [Fact]

    /// Loads and validates the supported subset of a schema 1 definition.
    ///
    /// Only the static GET, secret header, dotted sources, used/limit window, compact note
    /// placeholders and text fact syntax used by the synthetic definition are accepted. Every
    /// object is checked for unexpected keys; errors never echo definition contents.
    static func parse(_ data: Data) throws -> DeclarativeProviderDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw DeclarativeInterpreterError.invalidDefinition
        }

        let rootObject = try StrictDefinition.object(
            root,
            keys: [
                "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                "fallbackSymbol", "tintHex", "credentials", "requests", "windows", "facts",
            ]
        )
        guard StrictDefinition.integer(rootObject["schema"]) == 1 else {
            throw DeclarativeInterpreterError.invalidDefinition
        }

        let id = try StrictDefinition.nonBlankText(rootObject["id"])
        guard id == "synthetic",
              id.range(of: "^[a-z0-9]+(?:-[a-z0-9]+)*$", options: .regularExpression) != nil else {
            throw DeclarativeInterpreterError.invalidDefinition
        }
        let displayName = try StrictDefinition.nonBlankText(rootObject["displayName"])
        let vendor = try StrictDefinition.nonBlankText(rootObject["vendor"])
        let summary = try StrictDefinition.nonBlankText(rootObject["summary"])
        let status = try StrictDefinition.nonBlankText(rootObject["status"])
        guard status == "experimental" || status == "verified" else {
            throw DeclarativeInterpreterError.invalidDefinition
        }
        let documentation = try StrictDefinition.httpsURL(rootObject["documentation"])
        let fallbackSymbol = try StrictDefinition.nonBlankText(rootObject["fallbackSymbol"])
        guard fallbackSymbol == "square.stack.3d.up" else {
            throw DeclarativeInterpreterError.invalidDefinition
        }
        let tintHex = try StrictDefinition.nonBlankText(rootObject["tintHex"])
        guard tintHex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else {
            throw DeclarativeInterpreterError.invalidDefinition
        }

        let credentials = try StrictDefinition.object(rootObject["credentials"], keys: ["secret", "settings"])
        let secret = try StrictDefinition.object(credentials["secret"], keys: ["label", "env"])
        let secretLabel = try StrictDefinition.nonBlankText(secret["label"])
        let secretEnvironmentNames = try StrictDefinition.textArray(secret["env"])
        guard !secretEnvironmentNames.isEmpty,
              secretEnvironmentNames.allSatisfy({
                  $0.range(of: "^[A-Z][A-Z0-9_]*$", options: .regularExpression) != nil
              }),
              StrictDefinition.emptyArray(credentials["settings"]) else {
            throw DeclarativeInterpreterError.invalidDefinition
        }

        let requestValues = try StrictDefinition.array(rootObject["requests"])
        guard requestValues.count == 1 else { throw DeclarativeInterpreterError.invalidDefinition }
        let requestObject = try StrictDefinition.object(
            requestValues[0],
            keys: ["id", "method", "url", "headers"]
        )
        let requestID = try StrictDefinition.nonBlankText(requestObject["id"])
        guard requestID == "quotas" else { throw DeclarativeInterpreterError.invalidDefinition }
        let method = try StrictDefinition.nonBlankText(requestObject["method"])
        guard method == "GET" else { throw DeclarativeInterpreterError.invalidDefinition }
        let requestURL = try StrictDefinition.staticHTTPSURL(requestObject["url"])
        guard requestURL.absoluteString == "https://api.synthetic.new/v2/quotas" else {
            throw DeclarativeInterpreterError.invalidDefinition
        }
        let headers = try StrictDefinition.stringObject(requestObject["headers"])
        guard headers.count == 1,
              let header = headers.first,
              header.key == "Authorization",
              header.value == "Bearer {{secret}}" else {
            throw DeclarativeInterpreterError.invalidDefinition
        }

        let windowValues = try StrictDefinition.array(rootObject["windows"])
        let windows = try windowValues.map { value -> Window in
            let object = try StrictDefinition.object(
                value,
                keys: ["id", "title", "used", "limit", "note"]
            )
            let usedPath = try StrictDefinition.sourcePath(object["used"])
            let limitPath = try StrictDefinition.sourcePath(object["limit"])
            let note = try StrictDefinition.nonBlankText(object["note"])
            try StrictDefinition.validateNoteTemplate(note)
            return Window(
                id: try StrictDefinition.nonBlankText(object["id"]),
                title: try StrictDefinition.nonBlankText(object["title"]),
                usedPath: usedPath,
                limitPath: limitPath,
                noteTemplate: note
            )
        }

        let factValues = try StrictDefinition.array(rootObject["facts"])
        let facts = try factValues.map { value -> Fact in
            let object = try StrictDefinition.object(value, keys: ["label", "value", "style"])
            guard try StrictDefinition.nonBlankText(object["style"]) == "text" else {
                throw DeclarativeInterpreterError.invalidDefinition
            }
            return Fact(
                label: try StrictDefinition.nonBlankText(object["label"]),
                valuePath: try StrictDefinition.sourcePath(object["value"])
            )
        }
        guard !windows.isEmpty || !facts.isEmpty else {
            throw DeclarativeInterpreterError.invalidDefinition
        }

        return DeclarativeProviderDefinition(
            id: id,
            displayName: displayName,
            vendor: vendor,
            summary: summary,
            status: status,
            documentation: documentation,
            fallbackSymbol: fallbackSymbol,
            tintHex: tintHex,
            secretLabel: secretLabel,
            secretEnvironmentNames: secretEnvironmentNames,
            request: Request(
                id: requestID,
                method: method,
                url: requestURL,
                headerName: header.key,
                headerTemplate: header.value
            ),
            windows: windows,
            facts: facts
        )
    }
}

/// A window emitted by the first declarative interpreter, retaining schema-optional fields as nil.
struct DeclarativeWindowReading: Sendable, Equatable {
    var id: String
    var title: String
    var kind: String?
    var usedFraction: Double
    var resetsAt: Date?
    var durationSeconds: TimeInterval?
    var note: String?
}

/// A labelled text fact emitted by a declarative definition.
struct DeclarativeFactReading: Sendable, Equatable {
    var label: String
    var value: String
}

/// A provider-independent result that can later be adapted to the app's account reading model.
struct DeclarativeReading: Sendable, Equatable {
    var planName: String?
    var windows: [DeclarativeWindowReading]
    var facts: [DeclarativeFactReading]
}

/// Executes the supported schema subset with an injected HTTP client and request-local secret.
enum DeclarativeInterpreter {
    /// Fetches and interprets one definition without accessing accounts, keychain or the live network itself.
    static func read(
        definition: DeclarativeProviderDefinition,
        secret: String,
        using http: any HTTPClient,
        now: Date = Date()
    ) async throws -> DeclarativeReading {
        guard !secret.isEmpty else { throw ProviderError.needsAuthentication("Check the API key.") }

        let header = definition.request.headerTemplate.replacingOccurrences(of: "{{secret}}", with: secret)
        let request = HTTPRequest(
            method: definition.request.method,
            url: definition.request.url,
            headers: [definition.request.headerName: header]
        )

        let response: HTTPResponse
        do {
            response = try await http.send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // The HTTP implementation owns transport details; do not echo arbitrary errors or the request.
            throw ProviderError.network(NetworkMessages.connectionFailed)
        }

        switch response.status {
        case 200:
            break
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
        default:
            throw ProviderError.unavailable("The provider has no usage available for this account.")
        }

        let payload: JSONValue
        do {
            payload = try JSONValue.parse(response.body)
        } catch {
            throw DeclarativeInterpreterError.invalidResponse
        }

        let windows = definition.windows.compactMap { window -> DeclarativeWindowReading? in
            guard let used = Self.number(at: window.usedPath, in: payload),
                  let limit = Self.number(at: window.limitPath, in: payload),
                  limit > 0 else {
                return nil
            }

            let rawFraction = used / limit
            let fraction = rawFraction.isFinite
                ? min(1, max(0, rawFraction))
                : (used > 0 ? 1 : 0)
            let rawRemaining = limit - used
            let note = rawRemaining.isFinite
                ? Self.render(window.noteTemplate, used: used, limit: limit, remaining: max(0, rawRemaining))
                : nil
            return DeclarativeWindowReading(
                id: window.id,
                title: window.title,
                kind: nil,
                usedFraction: fraction,
                resetsAt: nil,
                durationSeconds: nil,
                note: note
            )
        }

        let facts = definition.facts.compactMap { fact -> DeclarativeFactReading? in
            guard let value = Self.value(at: fact.valuePath, in: payload),
                  let text = Self.textValue(value) else {
                return nil
            }
            return DeclarativeFactReading(label: fact.label, value: text)
        }

        guard !windows.isEmpty || !facts.isEmpty else {
            throw DeclarativeInterpreterError.invalidResponse
        }
        return DeclarativeReading(planName: nil, windows: windows, facts: facts)
    }

    private static func number(at path: String, in value: JSONValue) -> Double? {
        self.value(at: path, in: value)?.doubleValue
    }

    private static func value(at path: String, in value: JSONValue) -> JSONValue? {
        var current = value
        for key in path.split(separator: ".", omittingEmptySubsequences: false) {
            guard let object = current.objectValue, let next = object[String(key)] else { return nil }
            current = next
        }
        return current
    }

    private static func textValue(_ value: JSONValue) -> String? {
        switch value {
        case .string(let text):
            return text
        case .number(let number) where number.isFinite:
            var text = String(number)
            if !text.contains("e"), !text.contains("E"), text.contains(".") {
                while text.hasSuffix("0") { text.removeLast() }
                if text.hasSuffix(".") { text.removeLast() }
            }
            return text
        default:
            return nil
        }
    }

    private static func render(_ template: String, used: Double, limit: Double, remaining: Double) -> String {
        template
            .replacingOccurrences(of: "{{used}}", with: compact(used))
            .replacingOccurrences(of: "{{limit}}", with: compact(limit))
            .replacingOccurrences(of: "{{remaining}}", with: compact(remaining))
    }

    /// Matches the schema's locale-independent three-significant-digit compact number rendering.
    static func compact(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let negative = value < 0
        let magnitude = abs(value)
        guard magnitude > 0 else { return "0" }
        let units: [(threshold: Double, suffix: String)] = [
            (1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "k"),
        ]
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.roundingMode = .halfEven

        var selectedIndex = units.firstIndex(where: { magnitude >= $0.threshold })
        while true {
            let scaled = selectedIndex.map { magnitude / units[$0].threshold } ?? magnitude
            let exponent = Int(floor(log10(scaled)))
            formatter.maximumFractionDigits = min(340, max(0, 2 - exponent))
            let text = formatter.string(from: NSNumber(value: scaled)) ?? String(scaled)
            guard let rounded = Double(text), rounded >= 1000 else {
                let suffix = selectedIndex.map { units[$0].suffix } ?? ""
                return (negative ? "-" : "") + text + suffix
            }

            if let currentIndex = selectedIndex, currentIndex > 0 {
                selectedIndex = currentIndex - 1
            } else if selectedIndex == nil, let kiloIndex = units.firstIndex(where: { $0.suffix == "k" }) {
                selectedIndex = kiloIndex
            } else {
                let suffix = selectedIndex.map { units[$0].suffix } ?? ""
                return (negative ? "-" : "") + text + suffix
            }
        }
    }
}

private enum DeclarativeInterpreterError {
    static let invalidDefinition = ProviderError.invalidResponse(
        "The declarative provider definition is invalid or uses unsupported syntax."
    )
    static let invalidResponse = ProviderError.invalidResponse(
        "The provider sent a response Cupo could not read."
    )
}

private enum StrictDefinition {
    static func object(_ value: JSONValue?, keys expected: Set<String>) throws -> [String: JSONValue] {
        guard let members = value?.objectValue, Set(members.keys) == expected else {
            throw DeclarativeInterpreterError.invalidDefinition
        }
        return members
    }

    static func array(_ value: JSONValue?) throws -> [JSONValue] {
        guard let elements = value?.arrayValue else { throw DeclarativeInterpreterError.invalidDefinition }
        return elements
    }

    static func nonBlankText(_ value: JSONValue?) throws -> String {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DeclarativeInterpreterError.invalidDefinition
        }
        return text
    }

    static func integer(_ value: JSONValue?) -> Int? {
        guard case .number(let number)? = value,
              number.isFinite,
              number.rounded(.towardZero) == number,
              number >= Double(Int.min), number < Double(Int.max) else {
            return nil
        }
        return Int(number)
    }

    static func emptyArray(_ value: JSONValue?) -> Bool {
        guard let array = value?.arrayValue else { return false }
        return array.isEmpty
    }

    static func textArray(_ value: JSONValue?) throws -> [String] {
        guard let values = value?.arrayValue else { throw DeclarativeInterpreterError.invalidDefinition }
        return try values.map(nonBlankText)
    }

    static func stringObject(_ value: JSONValue?) throws -> [String: String] {
        guard let object = value?.objectValue else { throw DeclarativeInterpreterError.invalidDefinition }
        var result: [String: String] = [:]
        for (key, value) in object {
            guard !key.isEmpty else { throw DeclarativeInterpreterError.invalidDefinition }
            result[key] = try nonBlankText(value)
        }
        return result
    }

    static func httpsURL(_ value: JSONValue?) throws -> URL {
        let text = try nonBlankText(value)
        guard let components = URLComponents(string: text),
              components.scheme == "https",
              components.host != nil,
              let url = components.url else {
            throw DeclarativeInterpreterError.invalidDefinition
        }
        return url
    }

    static func staticHTTPSURL(_ value: JSONValue?) throws -> URL {
        let text = try nonBlankText(value)
        guard !text.contains("{{"), !text.contains("}}") else {
            throw DeclarativeInterpreterError.invalidDefinition
        }
        return try httpsURL(.string(text))
    }

    static func sourcePath(_ value: JSONValue?) throws -> String {
        let source = try object(value, keys: ["path"])
        let path = try nonBlankText(source["path"])
        let segments = path.split(separator: ".", omittingEmptySubsequences: false)
        guard !segments.isEmpty,
              segments.allSatisfy({
                  $0.range(of: "^[A-Za-z_][A-Za-z0-9_-]*$", options: .regularExpression) != nil
              }) else {
            throw DeclarativeInterpreterError.invalidDefinition
        }
        return path
    }

    static func validateNoteTemplate(_ value: String) throws {
        var remainder = value[...]
        while !remainder.isEmpty {
            if remainder.hasPrefix("{{") {
                guard let closing = remainder.dropFirst(2).range(of: "}}") else {
                    throw DeclarativeInterpreterError.invalidDefinition
                }
                let name = remainder.dropFirst(2)[..<closing.lowerBound]
                guard name == "used" || name == "limit" || name == "remaining" else {
                    throw DeclarativeInterpreterError.invalidDefinition
                }
                remainder = remainder[closing.upperBound...]
            } else if remainder.hasPrefix("}}") {
                throw DeclarativeInterpreterError.invalidDefinition
            } else {
                remainder = remainder.dropFirst()
            }
        }
    }
}
