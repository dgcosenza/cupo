import Foundation
import CupoCore

/// Parsing and formatting helpers shared by the Codex mappers.
///
/// `JSONValue.parse` describes malformed input in its own words; these helpers replace that with the Codex
/// sentence, so every unreadable response reaches the user in the same wording the specification gives.
enum CodexMappingSupport {
    /// The document as a JSON object. Text that is not JSON, and JSON that is not an object, is an unreadable response.
    static func parseObject(_ data: Data) throws -> JSONValue {
        let document: JSONValue
        do {
            document = try JSONValue.parse(data)
        } catch {
            throw ProviderError.invalidResponse(CodexMessage.unreadable)
        }
        guard document.objectValue != nil else {
            throw ProviderError.invalidResponse(CodexMessage.unreadable)
        }
        return document
    }

    /// The text of a string value without surrounding whitespace, or `nil` when it is absent or empty.
    static func nonEmptyText(_ value: JSONValue) -> String? {
        guard let text = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        return text
    }

    /// A finite number above zero, or `nil`. Zero counts as "not reported" for window lengths.
    static func positiveNumber(_ value: JSONValue) -> Double? {
        guard let number = value.doubleValue, number > 0 else { return nil }
        return number
    }

    /// A reset instant: ISO 8601 text, or Unix time as a number or as text, in seconds or milliseconds.
    static func resetDate(_ value: JSONValue) -> Date? {
        if let date = FlexibleDateParser.date(from: value) {
            return date
        }
        guard let number = value.doubleValue else { return nil }
        return FlexibleDateParser.date(from: .number(number))
    }

    /// The plan as shown to the user: the first letter upper case and the rest lower case, so `plus` becomes `Plus`.
    static func planName(_ value: JSONValue) -> String? {
        guard let raw = nonEmptyText(value) else { return nil }
        return raw.prefix(1).uppercased() + raw.dropFirst().lowercased()
    }

    /// The "Limit resets available" fact, present only when the count is above zero.
    static func resetsAvailableFact(_ count: JSONValue) -> UsageFact? {
        guard let available = count.intValue, available > 0 else { return nil }
        return UsageFact(label: String(localized: "Limit resets available"), value: String(available))
    }

    /// A number with at most two decimals and no trailing zeros, written with a period as the separator.
    static func formatted(_ number: Double) -> String {
        String(format: "%g", (number * 100).rounded() / 100)
    }
}
