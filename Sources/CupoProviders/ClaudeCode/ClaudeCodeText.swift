import Foundation

/// Text helpers shared by the Claude Code plan naming and the usage mapping.
enum ClaudeCodeText {
    /// The text with its first character upper-cased and the rest left as it was sent.
    static func capitalizingFirst(_ text: String) -> String {
        guard let first = text.first else {
            return text
        }
        return first.uppercased() + text.dropFirst()
    }

    /// The words of `text`, separated by `_`, `-` or spaces, each with its first character upper-cased and joined by one
    /// space: `claude_design` becomes `Claude Design`. Used for the names of limits that the provider sends in a key.
    static func titleCase(_ text: String) -> String {
        text.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " })
            .map { capitalizingFirst(String($0)) }
            .joined(separator: " ")
    }

    /// The text without surrounding whitespace, or `nil` when it is absent or blank.
    static func nonBlank(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
