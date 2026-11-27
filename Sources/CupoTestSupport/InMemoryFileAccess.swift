import Foundation
import CupoCore

/// `FileAccess` that keeps files and symbolic links in memory.
///
/// Directories exist implicitly: every ancestor of a stored path is a directory. Symbolic links are followed
/// in every path component, and a write goes through a link in its parent directory, as it would on disk.
/// Invariant: `entries` is accessed only under `lock`; the path helpers are called with that lock held.
public final class InMemoryFileAccess: FileAccess, @unchecked Sendable {
    private enum Entry {
        case file(Data, modified: Date)
        case symlink(String)
    }

    /// Bounds the link chain so a loop of links cannot recurse forever.
    private static let maximumLinkHops = 32

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    /// Creates an empty file system.
    public init() {}

    /// Stores a text file, replacing whatever was stored at that path.
    public func setFile(_ url: URL, _ contents: String, modified: Date = Date(timeIntervalSince1970: 0)) {
        setFile(url, data: Data(contents.utf8), modified: modified)
    }

    /// Stores a binary file, replacing whatever was stored at that path.
    public func setFile(_ url: URL, data: Data, modified: Date = Date(timeIntervalSince1970: 0)) {
        lock.withLock {
            entries[writeKey(for: url)] = .file(data, modified: modified)
        }
    }

    /// Stores a symbolic link at `url` that points to `destination`.
    public func setSymlink(_ url: URL, to destination: URL) {
        lock.withLock {
            entries[writeKey(for: url)] = .symlink(Self.normalized(destination.path))
        }
    }

    /// Removes the entry at `url` and everything stored beneath it.
    public func remove(_ url: URL) {
        lock.withLock {
            let key = writeKey(for: url)
            entries = entries.filter { $0.key != key && !$0.key.hasPrefix(key + "/") }
        }
    }

    /// Returns the stored bytes. Throws when the path is missing or names a directory.
    public func contents(of url: URL) throws -> Data {
        try lock.withLock {
            let path = resolvePath(of: url)
            switch entries[path] {
            case .file(let data, _)?:
                return data
            case .symlink?:
                throw CocoaError(.fileReadUnknown)
            case nil:
                throw hasChildren(path) ? CocoaError(.fileReadUnknown) : CocoaError(.fileReadNoSuchFile)
            }
        }
    }

    /// `true` for a stored file, for the root, and for any directory that contains stored entries.
    public func fileExists(at url: URL) -> Bool {
        lock.withLock {
            let path = resolvePath(of: url)
            if case .file? = entries[path] {
                return true
            }
            return path == "/" || hasChildren(path)
        }
    }

    /// The direct children of a directory, sorted by name. Throws when the path is missing or is a file.
    public func contentsOfDirectory(at url: URL) throws -> [URL] {
        try lock.withLock {
            let path = resolvePath(of: url)
            if case .file? = entries[path] {
                throw CocoaError(.fileReadUnknown)
            }
            let prefix = path == "/" ? "/" : path + "/"
            var names = Set<String>()
            for key in entries.keys where key.hasPrefix(prefix) {
                if let first = key.dropFirst(prefix.count).split(separator: "/").first {
                    names.insert(String(first))
                }
            }
            guard !names.isEmpty else {
                throw CocoaError(.fileNoSuchFile)
            }
            return names.sorted().map { url.appendingPathComponent($0) }
        }
    }

    /// The modification date given to `setFile`, or `nil` for a missing path or a directory.
    public func modificationDate(of url: URL) -> Date? {
        lock.withLock {
            if case .file(_, let modified)? = entries[resolvePath(of: url)] {
                return modified
            }
            return nil
        }
    }

    /// The path with every symbolic link in it replaced by its target.
    public func resolvingSymlinks(in url: URL) -> URL {
        URL(fileURLWithPath: lock.withLock { resolvePath(of: url) })
    }

    /// The path with every link resolved, in the form stored in `entries`. Caller holds `lock`.
    private func resolvePath(of url: URL) -> String {
        resolve(Self.normalized(url.path), hops: 0)
    }

    private func resolve(_ path: String, hops: Int) -> String {
        var current = "/"
        for component in path.split(separator: "/") {
            let next = current == "/" ? "/" + String(component) : current + "/" + String(component)
            if case .symlink(let target)? = entries[next], hops < Self.maximumLinkHops {
                current = resolve(target, hops: hops + 1)
            } else {
                current = next
            }
        }
        return current
    }

    /// The key a write to `url` is stored under: the parent is resolved through links, the last component is not.
    private func writeKey(for url: URL) -> String {
        let normalized = Self.normalized(url.path)
        guard let slash = normalized.lastIndex(of: "/") else { return normalized }
        let parent = String(normalized[..<slash])
        let name = String(normalized[normalized.index(after: slash)...])
        let resolvedParent = parent.isEmpty ? "/" : resolve(parent, hops: 0)
        return resolvedParent == "/" ? "/" + name : resolvedParent + "/" + name
    }

    private func hasChildren(_ path: String) -> Bool {
        let prefix = path == "/" ? "/" : path + "/"
        return entries.keys.contains { $0.hasPrefix(prefix) && $0 != path }
    }

    /// An absolute path with `.` and `..` removed and no trailing slash, except for the root.
    private static func normalized(_ path: String) -> String {
        var result = URL(fileURLWithPath: path).standardizedFileURL.path
        while result.count > 1 && result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }
}
