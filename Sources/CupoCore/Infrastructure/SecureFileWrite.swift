import Foundation

/// Writes a document by creating an owner-only temporary file first and then renaming it into place.
///
/// The temporary file carries the data at every moment, so it never exists with the default, readable mode. The rename is
/// atomic: a reader sees either the old document or the new one, and a failed write leaves the old one untouched.
public enum SecureFileWrite {
    /// The suffix of a temporary file. It is removed after the rename, whether the write succeeded or not.
    private static let temporarySuffix = ".cupo-write.tmp"

    /// Creates an empty owner-only file in `folder` for one atomic replacement.
    static func makeTemporaryFile(in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(".cupo-write-\(UUID().uuidString)\(temporarySuffix)")
        guard FileManager.default.createFile(atPath: url.path, contents: nil,
                                             attributes: [.posixPermissions: NSNumber(value: 0o600)]) else {
            throw PersistenceError.unwritable(url.lastPathComponent)
        }
        return url
    }

    /// Atomically replaces the file at `url` with `data`. The result is owner-only, even when the file it replaces was not.
    public static func write(_ data: Data, to url: URL) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: NSNumber(value: 0o700)])
        let temporary = try makeTemporaryFile(in: folder)
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            // Writing to the file created above keeps its mode; the attributes are set again so that the guarantee holds
            // whatever the platform's write does to an existing file.
            try data.write(to: temporary)
            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o600)],
                                                  ofItemAtPath: temporary.path)
            guard rename(temporary.path, url.path) == 0 else {
                throw PersistenceError.unwritable(url.lastPathComponent)
            }
            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o600)],
                                                  ofItemAtPath: url.path)
        } catch let error as PersistenceError {
            throw error
        } catch {
            throw PersistenceError.unwritable(url.lastPathComponent)
        }
    }
}
