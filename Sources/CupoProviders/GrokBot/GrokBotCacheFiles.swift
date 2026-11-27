import Foundation
import CupoCore

/// Locates the weekly-usage cache entry of the Grok Bot app inside its `sand-client-persistence` folder.
///
/// The app writes one `<base32>.blob` file per cache entry; the Base32 text spells a UTF-8 key. Each signed-in
/// account has its own weekly-usage entry, so the newest matching file holds the reading to show.
enum GrokBotCacheFiles {
    /// The app’s data folder, used when the account does not override it.
    private static let defaultSupportPath = "~/Library/Application Support/Grok Bot"
    /// The folder inside the data folder that holds the cache entries.
    private static let folderName = "sand-client-persistence"

    private static let blobSuffix = ".blob"
    private static let weeklyKeySuffix = ".weekly-usage.cache"

    /// The cache folder under the account’s data-folder override, or under the default data folder when there is none.
    static func folder(supportPath: String?, in environment: ProviderEnvironment) -> URL {
        environment.expandingTilde(supportPath ?? defaultSupportPath)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    /// The newest weekly-usage entry in `folder`, or `nil` when there is none. Throws when the folder cannot be listed.
    static func newestWeeklyUsageFile(in folder: URL, files: any FileAccess) throws -> URL? {
        let candidates = try files.contentsOfDirectory(at: folder).compactMap { url -> Candidate? in
            guard let key = key(fromFileName: url.lastPathComponent), key.hasSuffix(weeklyKeySuffix) else {
                return nil
            }
            return Candidate(url: url, key: key, modified: files.modificationDate(of: url) ?? .distantPast)
        }
        // Equal dates are settled by key, so the choice never depends on the order in which the folder is listed.
        return candidates.min { lhs, rhs in
            lhs.modified != rhs.modified ? lhs.modified > rhs.modified : lhs.key < rhs.key
        }?.url
    }

    /// The key that a `<base32>.blob` file name spells, or `nil` when the name is not Base32 text of UTF-8 bytes.
    static func key(fromFileName name: String) -> String? {
        guard name.hasSuffix(blobSuffix) else {
            return nil
        }
        let encoded = String(name.dropLast(blobSuffix.count))
        guard let bytes = Base32.decode(encoded) else {
            return nil
        }
        return String(data: bytes, encoding: .utf8)
    }

    /// A matching entry together with the facts used to choose it.
    private struct Candidate {
        let url: URL
        let key: String
        let modified: Date
    }
}
