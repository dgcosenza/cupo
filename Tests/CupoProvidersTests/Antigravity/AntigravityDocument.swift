import Foundation
import CupoCore

/// Builders for `/usage` documents in the shapes the mapper and parser tests need.
///
/// Each builder returns a `JSONValue` directly, so a test states the exact shape it means. A `nil` argument
/// leaves that member out of the document; pass `.null` to send an explicit `null`.
enum AntigravityDocument {
    /// A complete successful `/usage` document holding `groups`.
    static func document(groups: [JSONValue]) -> JSONValue {
        .object([
            "status": .string("SUCCESS"),
            "command": .object([
                "name": .string("usage"),
                "data": .object(["groups": .array(groups)]),
            ]),
        ])
    }

    /// One quota group. A `nil` name or description is left out.
    static func group(name: String? = "Models", description: String? = nil, buckets: [JSONValue]) -> JSONValue {
        var fields: [String: JSONValue] = ["buckets": .array(buckets)]
        if let name {
            fields["name"] = .string(name)
        }
        if let description {
            fields["description"] = .string(description)
        }
        return .object(fields)
    }

    /// One bucket. Every `nil` member is left out of the document.
    static func bucket(
        id: String? = "bucket",
        name: String? = "Limit",
        window: String? = "weekly",
        remaining: JSONValue? = .number(0.5),
        resetTime: JSONValue? = nil,
        disabled: JSONValue? = nil
    ) -> JSONValue {
        var fields: [String: JSONValue] = [:]
        if let id {
            fields["id"] = .string(id)
        }
        if let name {
            fields["name"] = .string(name)
        }
        if let window {
            fields["window"] = .string(window)
        }
        if let remaining {
            fields["remaining_fraction"] = remaining
        }
        if let resetTime {
            fields["reset_time"] = resetTime
        }
        if let disabled {
            fields["disabled"] = disabled
        }
        return .object(fields)
    }

    /// A reset time written as Unix seconds, which keeps the tolerance boundaries exact.
    static func seconds(_ date: Date) -> JSONValue {
        .number(date.timeIntervalSince1970)
    }
}
