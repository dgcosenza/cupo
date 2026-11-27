import Foundation
import CupoCore

/// A parsed schema 1 declarative provider definition.
///
/// The parser accepts the schema features used by the shipped declarative providers and rejects
/// unknown keys, so an unsupported definition fails closed instead of being interpreted partially.
public struct DeclarativeDefinition: Sendable, Equatable {
    public struct Secret: Sendable, Equatable {
        public var label: String
        public var environmentNames: [String]
        public var help: String?
    }

    public struct Setting: Sendable, Equatable {
        public var key: String
        public var label: String
        public var placeholder: String
        public var help: String
        public var required: Bool
    }

    public struct Credentials: Sendable, Equatable {
        public var secret: Secret
        public var settings: [Setting]
    }

    public struct Request: Sendable, Equatable {
        public var id: String
        public var method: String
        public var urlTemplate: String
        public var headers: [String: String]
        public var body: JSONValue?
        public var okStatuses: Set<Int>
        public var captures: [Capture]
    }

    public struct Capture: Sendable, Equatable {
        public var name: String
        public var path: String
    }

    public struct ValueSource: Sendable, Equatable {
        public enum Origin: Sendable, Equatable {
            case path(from: String?, path: String, scale: Double?, negate: Bool, aggregate: Aggregate?)
            case literal(JSONValue)
        }

        public enum Aggregate: String, Sendable, Equatable {
            case sum
        }

        public var origin: Origin

        public static func path(
            from: String? = nil,
            path: String,
            scale: Double? = nil,
            negate: Bool = false,
            aggregate: Aggregate? = nil
        ) -> ValueSource {
            ValueSource(origin: .path(from: from, path: path, scale: scale, negate: negate, aggregate: aggregate))
        }

        public static func literal(_ value: JSONValue) -> ValueSource {
            ValueSource(origin: .literal(value))
        }
    }

    public struct KindMap: Sendable, Equatable {
        public var path: String
        public var from: String?
        public var map: [String: String]
    }

    public struct ResetSource: Sendable, Equatable {
        public enum Format: String, Sendable, Equatable {
            case rfc3339
            case epochSeconds
            case epochMilliseconds
        }

        public enum Rule: String, Sendable, Equatable {
            case nextMidnightUTC
            case startOfNextMonthUTC
        }

        public enum Source: Sendable, Equatable {
            case path(from: String?, path: String, format: Format)
            case rule(Rule)
        }

        public var source: Source
    }

    public struct Window: Sendable, Equatable {
        public var id: String
        public var title: String
        public var group: String?
        public var kind: String?
        public var kindFrom: KindMap?
        public var periodSeconds: Int?
        public var used: ValueSource?
        public var limit: ValueSource?
        public var remaining: ValueSource?
        public var percentUsed: ValueSource?
        public var percentRemaining: ValueSource?
        public var fractionUsed: ValueSource?
        public var fractionRemaining: ValueSource?
        public var resetsAt: ResetSource?
        public var note: String?
    }

    public struct Fact: Sendable, Equatable {
        public var label: String
        public var value: ValueSource
        public var style: String
        public var currency: ValueSource?
        public var minus: ValueSource?
    }

    public struct Plan: Sendable, Equatable {
        public var from: String?
        public var path: String
        public var style: String
    }

    public var id: String
    public var displayName: String
    public var vendor: String
    public var summary: String
    public var status: String
    public var documentation: URL
    public var fallbackSymbol: String
    public var tintHex: String
    public var usagePageURL: URL?
    public var credentials: Credentials
    public var requests: [Request]
    public var windows: [Window]
    public var facts: [Fact]
    public var plan: Plan?
    public var selfHosted: Bool

    /// Parses a schema 1 definition. Unknown keys, unsupported shapes and invalid values are rejected.
    public static func parse(_ data: Data) throws -> DeclarativeDefinition {
        let root: JSONValue
        do {
            root = try JSONValue.parse(data)
        } catch {
            throw ProviderError.invalidResponse("The declarative provider definition is invalid or uses unsupported syntax.")
        }
        return try Parser().parse(root)
    }

    /// Loads and parses a definition file from disk.
    public static func load(from url: URL) throws -> DeclarativeDefinition {
        try parse(Data(contentsOf: url))
    }
}
