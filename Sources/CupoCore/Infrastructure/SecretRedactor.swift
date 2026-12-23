import Foundation

/// Removes credential-shaped values from text before it leaves the app.
///
/// The patterns are strict: a value is replaced only when it carries a known credential prefix, follows an
/// `Authorization:` header or a token query parameter, or is a bearer token. Host names, versions, file names and
/// ordinary sentences are left alone. Every pattern is compiled once, and redaction is idempotent.
public enum SecretRedactor {
    /// The text put in place of a secret. It has no credential shape, so a second pass changes nothing.
    public static let mask = "[REDACTED]"

    private struct Rule {
        let expression: NSRegularExpression
        let template: String
    }

    /// Patterns and their replacement templates, in application order. A bearer value is handled before the header
    /// that may carry it, so neither the scheme nor the value survives.
    private static let rules: [Rule]? = {
        func make(_ pattern: String, template: String = mask) -> Rule? {
            guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return nil
            }
            return Rule(expression: expression, template: template)
        }
        let candidates: [(String, String)] = [
            (#"(\bBearer\s+)([A-Za-z0-9._~+/:=-]{6,})"#, "$1" + mask),
            (#"(\bAuthorization["']?\s*:\s*["']?)(?:(?:Bearer|Basic|Token|Digest|MAC)[ \t]+)?[^\s"',;]+"#, "$1" + mask),
            (#"\bsk-(?:or-v1-|ant-)?[A-Za-z0-9_-]{4,}"#, mask),
            (#"\bdca:[A-Za-z0-9._~+/:=-]{6,}"#, mask),
            (#"\bLLM_[A-Za-z0-9._~+/=-]{6,}"#, mask),
            (#"\bgh[pous]_[A-Za-z0-9]{8,}"#, mask),
            (#"\bgithub_pat_[A-Za-z0-9_]{8,}"#, mask),
            (#"\bxai-[A-Za-z0-9_-]{8,}"#, mask),
            (#"\bya29\.[A-Za-z0-9_-]{8,}"#, mask),
            (#"\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"#, mask),
            (#"([?&](?:access_token|refresh_token|client_secret|api_key|apikey|token|key)=)([^&\s"']+)"#, "$1" + mask),
        ]
        var built: [Rule] = []
        for (pattern, template) in candidates {
            guard let rule = make(pattern, template: template) else { return nil }
            built.append(rule)
        }
        return built
    }()

    /// Returns `text` with every credential-shaped value replaced by `mask`.
    ///
    /// The rules are literal and cannot fail to compile; if one ever did, the method masks the whole text rather than
    /// letting a credential through.
    public static func redact(_ text: String) -> String {
        guard let rules else { return mask }
        let mutable = NSMutableString(string: text)
        for rule in rules {
            let whole = NSRange(location: 0, length: mutable.length)
            rule.expression.replaceMatches(in: mutable, options: [], range: whole, withTemplate: rule.template)
        }
        return mutable as String
    }
}
