import Foundation
import CupoCore

/// Reads the files the Gemini CLI keeps in its home directory. Nothing here is ever written back.
enum GeminiCLISession {
    /// `true` when `settings.json` names a sign-in type other than the personal Google account. Any string other than
    /// `oauth-personal` counts, including a blank one. A missing or unreadable settings file names none.
    static func usesOtherSignIn(home: URL, files: any FileAccess) -> Bool {
        guard let settings = readObject(home.appendingPathComponent("settings.json"), files: files),
              let selected = settings["security"]["auth"]["selectedType"].stringValue else {
            return false
        }
        return selected != "oauth-personal"
    }

    /// The object stored in `oauth_creds.json`. Throws `notInstalled` when the file is missing and
    /// `invalidResponse` when it is not a JSON object.
    static func readCredentials(home: URL, files: any FileAccess) throws -> JSONValue {
        let url = home.appendingPathComponent("oauth_creds.json")
        guard files.fileExists(at: url) else {
            throw ProviderError.notInstalled(GeminiCLIMessage.notSignedIn)
        }
        guard let credentials = readObject(url, files: files) else {
            throw ProviderError.invalidResponse(GeminiCLIMessage.unreadable)
        }
        return credentials
    }

    /// The `active` account of `google_accounts.json`, or `nil` when the file is missing or has none.
    static func accountLabel(home: URL, files: any FileAccess) -> String? {
        guard let accounts = readObject(home.appendingPathComponent("google_accounts.json"), files: files) else {
            return nil
        }
        return nonBlankUntrimmed(accounts["active"].stringValue)
    }

    /// The instant `expiry_date` names. A number, or text holding one, is Unix milliseconds as the CLI writes it, never
    /// seconds; any other text is parsed as ISO 8601.
    static func expiryDate(in credentials: JSONValue) -> Date? {
        let value = credentials["expiry_date"]
        if let milliseconds = value.doubleValue {
            return Date(timeIntervalSince1970: milliseconds / 1_000)
        }
        return FlexibleDateParser.date(from: value)
    }

    /// `true` when the session expires within the next 60 seconds. A session with no known expiry is not expired.
    static func isExpired(_ expiresAt: Date?, now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt <= now.addingTimeInterval(60)
    }

    /// The text when it holds something other than white space, otherwise `nil`. The text is returned exactly as it was read, untrimmed.
    static func nonBlankUntrimmed(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    /// The file parsed as a JSON object, or `nil` when it is missing, unreadable, not JSON or not an object.
    private static func readObject(_ url: URL, files: any FileAccess) -> JSONValue? {
        guard let data = try? files.contents(of: url),
              let json = try? JSONValue.parse(data),
              json.objectValue != nil else {
            return nil
        }
        return json
    }
}
