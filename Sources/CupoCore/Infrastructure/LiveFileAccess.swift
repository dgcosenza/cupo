import Foundation

/// `FileAccess` backed by the real file system through `FileManager`.
public struct LiveFileAccess: FileAccess {
    /// Creates the file wrapper. It holds no state.
    public init() {}

    /// Returns the file’s bytes. Throws when the file is missing, is a directory or cannot be read.
    public func contents(of url: URL) throws -> Data {
        try Data(contentsOf: url)
    }

    /// `true` when something exists at `url`. Symbolic links are followed, so a dangling link is `false`.
    public func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// The direct children of the directory, including hidden ones. Throws when the directory is missing or unreadable.
    public func contentsOfDirectory(at url: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])
    }

    /// The file’s modification date, following symbolic links, or `nil` when it cannot be read.
    public func modificationDate(of url: URL) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        return attributes?[.modificationDate] as? Date
    }

    /// The URL with every symbolic link in its path resolved.
    public func resolvingSymlinks(in url: URL) -> URL {
        url.resolvingSymlinksInPath()
    }

    /// The file’s size in bytes, following symbolic links, or `nil` when no file exists at `url`.
    public func fileSize(of url: URL) -> UInt64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        return (attributes?[.size] as? NSNumber)?.uint64Value
    }

    /// Up to `maxLength` bytes starting at `offset`, read through a file handle, so the rest of a large file is never loaded.
    /// Empty at or past the end of the file.
    public func read(from url: URL, offset: UInt64, maxLength: Int) throws -> Data {
        guard maxLength > 0 else { return Data() }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: offset)
        return try handle.read(upToCount: maxLength) ?? Data()
    }
}
