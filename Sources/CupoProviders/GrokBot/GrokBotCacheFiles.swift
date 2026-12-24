import Foundation
import CupoCore

/// Locates the weekly-usage cache entry of the Grok Bot app inside its `sand-client-persistence` folder.
///
/// Older releases write `<base32>.blob` files whose Base32 name spells the UTF-8 cache key and whose body is raw JSON.
/// Grok Bot 1.15.0+ writes `<hash>.kblob` files whose first line is a JSON-encoded UTF-8 string key followed by `\n`
/// (or `\r\n`) and the JSON payload. Each signed-in account has its own weekly-usage entry, so the newest matching
/// file across both formats holds the reading to show.
enum GrokBotCacheFiles {
    /// Storage format of a cache entry inside `sand-client-persistence`.
    enum Format: Equatable {
        /// Legacy `<base32>.blob` containing raw JSON bytes.
        case blob
        /// Keyed `<hash>.kblob` containing a JSON string key on line 1, `\n`, and JSON payload bytes.
        case kblob
    }

    /// A located cache entry paired with the format needed to extract its JSON payload.
    struct Entry: Equatable {
        let url: URL
        let format: Format
    }

    /// The app’s data folder, used when the account does not override it.
    private static let defaultSupportPath = "~/Library/Application Support/Grok Bot"
    /// The folder inside the data folder that holds the cache entries.
    private static let folderName = "sand-client-persistence"

    private static let blobSuffix = ".blob"
    private static let kblobSuffix = ".kblob"
    private static let weeklyKeySuffix = ".weekly-usage.cache"
    /// Upper bound read from the head of a `.kblob` file when sniffing line 1, avoiding full reads of 100KB+ transcripts.
    static let maxKblobHeaderBytes = 4_096

    /// The cache folder under the account’s data-folder override, or under the default data folder when there is none.
    static func folder(supportPath: String?, in environment: ProviderEnvironment) -> URL {
        environment.expandingTilde(supportPath ?? defaultSupportPath)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    /// The newest weekly-usage entry in `folder` across `.blob` and `.kblob` files, or `nil` when there is none.
    /// Throws when the folder cannot be listed.
    static func newestWeeklyUsageEntry(in folder: URL, files: any FileAccess) throws -> Entry? {
        let candidates = try files.contentsOfDirectory(at: folder).compactMap { url -> Candidate? in
            let fileName = url.lastPathComponent
            guard let (format, key) = formatAndKey(for: url, fileName: fileName, files: files),
                  key.hasSuffix(weeklyKeySuffix) else {
                return nil
            }
            return Candidate(
                entry: Entry(url: url, format: format),
                key: key,
                fileName: fileName,
                modified: files.modificationDate(of: url) ?? .distantPast
            )
        }
        // Equal dates are settled by key, then file name, so the choice never depends on directory listing order.
        return candidates.min { lhs, rhs in
            if lhs.modified != rhs.modified {
                return lhs.modified > rhs.modified
            }
            if lhs.key != rhs.key {
                return lhs.key < rhs.key
            }
            return lhs.fileName < rhs.fileName
        }?.entry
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

    /// The JSON-encoded UTF-8 string key on line 1 of a `.kblob` file (before the first `\n`, tolerating `\r\n`),
    /// or `nil` when the header has no newline, is not valid UTF-8, or is not a valid JSON string.
    static func key(fromKblobHeader data: Data) -> String? {
        guard let newlineIndex = data.firstIndex(of: 0x0A) else {
            return nil
        }
        var lineEnd = newlineIndex
        if lineEnd > data.startIndex, data[data.index(before: lineEnd)] == 0x0D {
            lineEnd = data.index(before: lineEnd)
        }
        guard let lineText = String(data: Data(data[data.startIndex..<lineEnd]), encoding: .utf8),
              let parsed = try? JSONValue.parse(lineText),
              let key = parsed.stringValue else {
            return nil
        }
        return key
    }

    /// The JSON payload bytes following the first `\n` of a `.kblob` file, or `nil` when no newline is present.
    static func kblobPayload(from data: Data) -> Data? {
        guard let newlineIndex = data.firstIndex(of: 0x0A) else {
            return nil
        }
        let payloadStart = data.index(after: newlineIndex)
        return Data(data[payloadStart...])
    }

    private static func formatAndKey(for url: URL, fileName: String, files: any FileAccess) -> (Format, String)? {
        if fileName.hasSuffix(blobSuffix) {
            guard let decoded = key(fromFileName: fileName) else {
                return nil
            }
            return (.blob, decoded)
        }
        if fileName.hasSuffix(kblobSuffix) {
            guard let header = try? files.read(from: url, offset: 0, maxLength: maxKblobHeaderBytes),
                  let decoded = key(fromKblobHeader: header) else {
                return nil
            }
            return (.kblob, decoded)
        }
        return nil
    }

    /// A matching entry together with the facts used to choose it.
    private struct Candidate {
        let entry: Entry
        let key: String
        let fileName: String
        let modified: Date
    }
}
