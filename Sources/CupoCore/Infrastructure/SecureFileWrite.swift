import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Writes a document by creating an owner-only temporary file first and then renaming it into place.
///
/// The temporary file is opened with `O_CREAT | O_EXCL | O_NOFOLLOW` and mode `0600` from creation, written directly
/// through the opened descriptor and flushed with `fsync`, then atomically renamed into place. A reader sees either
/// the old document or the new one, and a failed write leaves the old one untouched.
public enum SecureFileWrite {
    /// The suffix of a temporary file. It is removed after the rename, whether the write succeeded or not.
    private static let temporarySuffix = ".cupo-write.tmp"

    /// Creates an empty owner-only file in `folder` for one atomic replacement.
    static func makeTemporaryFile(in folder: URL) throws -> URL {
        let (url, fd) = try openTemporaryFile(in: folder)
        close(fd)
        return url
    }

    /// Creates and opens an exclusive owner-only (`0600`, `O_NOFOLLOW`) temporary file in `folder`.
    private static func openTemporaryFile(in folder: URL) throws -> (URL, Int32) {
        let url = folder.appendingPathComponent(".cupo-write-\(UUID().uuidString)\(temporarySuffix)")
        let flags = O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW
        let fd = url.path.withCString { cPath in
            open(cPath, flags, mode_t(0o600))
        }
        guard fd >= 0 else {
            throw PersistenceError.unwritable(url.lastPathComponent)
        }
        return (url, fd)
    }

    /// Writes every byte of `data` to `fd`, retrying on `EINTR` and partial writes.
    private static func writeAll(_ data: Data, to fd: Int32, name: String) throws {
        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var written = 0
            let total = rawBuffer.count
            while written < total {
                let result = DarwinWrite(fd, base.advanced(by: written), total - written)
                if result < 0 {
                    if errno == EINTR {
                        continue
                    }
                    throw PersistenceError.unwritable(name)
                }
                if result == 0 {
                    throw PersistenceError.unwritable(name)
                }
                written += result
            }
        }
    }

    private static func DarwinWrite(_ fd: Int32, _ ptr: UnsafeRawPointer, _ count: Int) -> Int {
        #if canImport(Darwin)
        return Darwin.write(fd, ptr, count)
        #elseif canImport(Glibc)
        return Glibc.write(fd, ptr, count)
        #endif
    }

    /// Atomically replaces the file at `url` with `data`. The result is owner-only, even when the file it replaces was not.
    public static func write(_ data: Data, to url: URL) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: NSNumber(value: 0o700)])
        let (temporary, fd) = try openTemporaryFile(in: folder)
        var fdClosed = false
        defer {
            if !fdClosed {
                close(fd)
            }
            try? FileManager.default.removeItem(at: temporary)
        }
        do {
            try writeAll(data, to: fd, name: url.lastPathComponent)
            guard fchmod(fd, mode_t(0o600)) == 0 else {
                throw PersistenceError.unwritable(url.lastPathComponent)
            }
            guard fsync(fd) == 0 else {
                throw PersistenceError.unwritable(url.lastPathComponent)
            }
            let closeStatus = close(fd)
            fdClosed = true
            guard closeStatus == 0 else {
                throw PersistenceError.unwritable(url.lastPathComponent)
            }
            guard rename(temporary.path, url.path) == 0 else {
                throw PersistenceError.unwritable(url.lastPathComponent)
            }
        } catch let error as PersistenceError {
            throw error
        } catch {
            throw PersistenceError.unwritable(url.lastPathComponent)
        }
    }
}
