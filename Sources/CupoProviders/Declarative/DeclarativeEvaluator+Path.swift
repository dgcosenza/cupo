import Foundation
import CupoCore

extension DeclarativeEvaluator {
    static func responseValue(
        _ source: DeclarativeDefinition.ValueSource,
        responses: [String: JSONValue],
        settings: [String: String],
        defaultRequestID: String?
    ) -> JSONValue? {
        switch source.origin {
        case .literal(let value):
            return value
        case .path(let from, let path, _, _, let aggregate):
            let requestID = from ?? defaultRequestID
            guard let requestID, let root = responses[requestID] else { return nil }
            if aggregate == .sum {
                return aggregateSum(path: path, in: root, settings: settings)
            }
            return value(at: path, in: root, settings: settings)
        }
    }

    static func numericValue(
        _ source: DeclarativeDefinition.ValueSource,
        responses: [String: JSONValue],
        settings: [String: String],
        defaultRequestID: String?
    ) -> Double? {
        guard let raw = responseValue(source, responses: responses, settings: settings, defaultRequestID: defaultRequestID) else {
            return nil
        }
        return extractNumber(raw, source: source)
    }

    static func extractNumber(_ value: JSONValue, source: DeclarativeDefinition.ValueSource) -> Double? {
        guard var result = value.doubleValue else { return nil }
        if case .path(_, _, let scale, let negate, _) = source.origin {
            if let scale { result *= scale }
            if negate { result = -result }
        }
        return result.isFinite ? result : nil
    }

    static func value(at path: String, in root: JSONValue, settings: [String: String]) -> JSONValue? {
        let segments = splitPath(path)
        var current = root
        for segment in segments {
            guard let next = resolveSegment(segment, in: current, settings: settings) else { return nil }
            current = next
        }
        return current.isNull ? nil : current
    }

    private static func aggregateSum(path: String, in root: JSONValue, settings: [String: String]) -> JSONValue? {
        let values = valuesForAggregate(path: path, in: root, settings: settings)
        guard !values.isEmpty else { return nil }
        var sum = 0.0
        var found = false
        for value in values {
            guard let number = value.doubleValue, number.isFinite else { continue }
            sum += number
            found = true
        }
        guard found else { return nil }
        return .number(sum)
    }

    private static func valuesForAggregate(path: String, in root: JSONValue, settings: [String: String]) -> [JSONValue] {
        let segments = splitPath(path)
        return collectValues(segments: ArraySlice(segments), in: root, settings: settings)
    }

    private static func collectValues(segments: ArraySlice<PathSegment>, in current: JSONValue, settings: [String: String]) -> [JSONValue] {
        guard let segment = segments.first else { return current.isNull ? [] : [current] }
        let rest = segments.dropFirst()
        switch segment.selector {
        case .wildcard:
            guard let array = member(segment.key, in: current)?.arrayValue else { return [] }
            return array.flatMap { collectValues(segments: rest, in: $0, settings: settings) }
        default:
            guard let next = resolveSegment(segment, in: current, settings: settings) else { return [] }
            return collectValues(segments: rest, in: next, settings: settings)
        }
    }

    private struct PathSegment {
        var key: String
        var selector: Selector?
    }

    private enum Selector {
        case index(Int)
        case keyValue(key: String, value: String)
        case wildcard
    }

    private static func splitPath(_ path: String) -> [PathSegment] {
        var segments: [PathSegment] = []
        var current = ""
        var bracketDepth = 0
        for char in path {
            if char == "[", bracketDepth == 0 { bracketDepth += 1; current.append(char); continue }
            if char == "]", bracketDepth > 0 { bracketDepth -= 1; current.append(char); continue }
            if char == ".", bracketDepth == 0 {
                if let segment = parseSegment(current) { segments.append(segment) }
                current = ""
            } else {
                current.append(char)
            }
        }
        if let segment = parseSegment(current) { segments.append(segment) }
        return segments
    }

    private static func parseSegment(_ raw: String) -> PathSegment? {
        guard !raw.isEmpty else { return nil }
        guard let open = raw.firstIndex(of: "["), raw.hasSuffix("]") else {
            return PathSegment(key: raw, selector: nil)
        }
        let key = String(raw[..<open])
        let inside = String(raw[raw.index(after: open)..<raw.index(before: raw.endIndex)])
        if inside == "*" {
            return PathSegment(key: key, selector: .wildcard)
        }
        if let index = Int(inside), index >= 0 {
            return PathSegment(key: key, selector: .index(index))
        }
        if let eq = inside.firstIndex(of: "=") {
            let k = String(inside[..<eq])
            let v = String(inside[inside.index(after: eq)...])
            return PathSegment(key: key, selector: .keyValue(key: k, value: v))
        }
        return PathSegment(key: raw, selector: nil)
    }

    private static func resolveSegment(_ segment: PathSegment, in current: JSONValue, settings: [String: String]) -> JSONValue? {
        guard let value = member(segment.key, in: current) else { return nil }
        guard let selector = segment.selector else { return value }
        switch selector {
        case .index(let index):
            guard let array = value.arrayValue, array.indices.contains(index) else { return nil }
            return array[index]
        case .wildcard:
            return value // wildcard only meaningful in aggregate collection
        case .keyValue(let key, let expected):
            guard let array = value.arrayValue else { return nil }
            let resolvedExpected = resolveTemplate(expected, secret: "", settings: settings, captures: [:], now: Date(), percentEncode: false)
            return array.first { element in
                guard let members = element.objectValue, let field = members[key] else { return false }
                return textForValue(field) == resolvedExpected
            }
        }
    }

    private static func member(_ key: String, in value: JSONValue) -> JSONValue? {
        guard let members = value.objectValue, let next = members[key] else { return nil }
        return next
    }
}
