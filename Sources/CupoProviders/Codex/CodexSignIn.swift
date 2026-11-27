import Foundation
import CupoCore

/// What `auth.json` says about the Codex sign-in.
///
/// Only the access token, the account identifier and the presence of an API key are used. The file is parsed as a
/// whole, so the refresh and identity tokens pass through memory, but they are never extracted, returned or sent:
/// Cupo does not refresh sessions, and those tokens must not leave the file.
enum CodexSignIn {
    /// A ChatGPT sign-in. The token is returned for one request and kept nowhere else.
    case chatGPT(accessToken: String, accountID: String?)
    /// No ChatGPT token, but an API key is set. Usage windows exist only for ChatGPT plans.
    case apiKeyOnly
    /// Neither a ChatGPT token nor an API key.
    case signedOut

    /// Reads `auth.json` in `home`. Throws `notInstalled` when the file is missing and `invalidResponse` when it cannot be read.
    static func load(from home: URL, files: any FileAccess) throws -> CodexSignIn {
        let authFile = home.appendingPathComponent("auth.json")
        guard files.fileExists(at: authFile) else {
            throw ProviderError.notInstalled(CodexMessage.notSignedIn)
        }
        let document = try readDocument(at: authFile, files: files)
        let tokens = document["tokens"]
        if let accessToken = CodexMappingSupport.nonEmptyText(tokens["access_token"]) {
            return .chatGPT(
                accessToken: accessToken,
                accountID: CodexMappingSupport.nonEmptyText(tokens["account_id"])
            )
        }
        if CodexMappingSupport.nonEmptyText(document["OPENAI_API_KEY"]) != nil {
            return .apiKeyOnly
        }
        return .signedOut
    }

    /// The parsed file. An unreadable file and a file that is not a JSON object are both unreadable.
    private static func readDocument(at file: URL, files: any FileAccess) throws -> JSONValue {
        let data: Data
        do {
            data = try files.contents(of: file)
        } catch {
            throw ProviderError.invalidResponse(CodexMessage.unreadable)
        }
        return try CodexMappingSupport.parseObject(data)
    }
}
