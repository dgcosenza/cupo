import Foundation
import CupoCore

/// Finds the public OAuth client that the installed Gemini CLI ships with. Cupo never hard-codes it.
enum GeminiCLIClientDiscovery {
    /// The literal text the CLI writes in front of its client identifier and its client secret.
    private static let identifierMarker = Data("OAUTH_CLIENT_ID = \"".utf8)
    private static let secretMarker = Data("OAUTH_CLIENT_SECRET = \"".utf8)
    /// A client value is short. A closing quote farther away than this means the marker is not followed by a constant.
    private static let maximumValueLength = 512
    private static let quote = UInt8(ascii: "\"")

    /// The client named by the first script that holds both markers: a direct `.js` child of the folder that holds the
    /// CLI’s resolved executable, and then the bundled core package. `nil` when neither names a client.
    static func oauthClient(cliPath: String?, environment: ProviderEnvironment) -> (id: String, secret: String)? {
        guard let executable = executable(cliPath: cliPath, environment: environment) else {
            return nil
        }
        let directory = environment.files.resolvingSymlinks(in: executable).deletingLastPathComponent()
        if let client = client(inScriptsIn: directory, files: environment.files) {
            return client
        }
        let fallback = ["node_modules", "@google", "gemini-cli-core", "dist", "src", "code_assist", "oauth2.js"]
            .reduce(directory.deletingLastPathComponent()) { $0.appendingPathComponent($1) }
        return client(inFile: fallback, files: environment.files)
    }

    /// The executable named in the account settings, or the one the process runner locates.
    private static func executable(cliPath: String?, environment: ProviderEnvironment) -> URL? {
        if let cliPath {
            return environment.expandingTilde(cliPath)
        }
        return environment.processes.locate("gemini")
    }

    /// Scans the direct children of `directory` whose names end in `.js`, in name order.
    private static func client(inScriptsIn directory: URL, files: any FileAccess) -> (id: String, secret: String)? {
        guard let children = try? files.contentsOfDirectory(at: directory) else {
            return nil
        }
        let scripts = children
            .filter { $0.lastPathComponent.hasSuffix(".js") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for script in scripts {
            if let client = client(inFile: script, files: files) {
                return client
            }
        }
        return nil
    }

    /// The client that the file at `url` names, provided it names both values.
    private static func client(inFile url: URL, files: any FileAccess) -> (id: String, secret: String)? {
        guard let data = try? files.contents(of: url),
              let id = value(after: identifierMarker, in: data),
              let secret = value(after: secretMarker, in: data) else {
            return nil
        }
        return (id, secret)
    }

    /// The text between the first `marker` and the next double quote. `nil` when the marker or the quote is missing,
    /// when the text is empty, or when it is not UTF-8. The bytes are searched as they are, so a large binary file is
    /// never decoded as text.
    private static func value(after marker: Data, in data: Data) -> String? {
        guard let found = data.range(of: marker) else {
            return nil
        }
        let start = found.upperBound
        let end = min(data.endIndex, start + maximumValueLength)
        guard let close = data[start..<end].firstIndex(of: quote), close > start else {
            return nil
        }
        return String(data: data[start..<close], encoding: .utf8)
    }
}
