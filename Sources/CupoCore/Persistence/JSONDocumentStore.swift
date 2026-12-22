import Foundation
import os

/// A decoded document, and how many of its entries the decoder had to leave out.
struct DecodedDocument<Value> {
    var value: Value
    var skippedEntries: Int
}

/// What reading a document had to leave out, so the storage can tell the user about it.
struct ReadReport: Equatable {
    /// Entries of a list or map that could not be decoded and were skipped.
    var skippedEntries = 0
    /// `true` when the whole file could not be decoded and was moved aside.
    var quarantined = false
    /// `true` when a copy of the original bytes is in the data folder. A read-only folder never gets one.
    var keptCopy = false
}

/// Reads and writes the JSON documents behind `FileAppStorage`.
///
/// Callers hold the storage lock around every call, so one logical update (read,
/// merge, write) never interleaves with another. A store with `mayChangeFiles == false` belongs to a folder
/// that is another tool’s home: it reads what it can and never writes, moves or copies a file there.
struct JSONDocumentStore: Sendable {
    /// Supplies the timestamp used in quarantine file names.
    let clock: @Sendable () -> Date
    /// `false` in a folder that belongs to another tool. Such a folder is only ever read.
    let mayChangeFiles: Bool

    private static let logger = Logger(subsystem: "net.fnxlabs.cupo", category: "persistence")
    /// Bounds the search for a free quarantine name, so a crowded folder cannot loop forever.
    private static let maxQuarantineNames = 1000

    /// The decoded document, or `nil` when there is no file. A file that exists but cannot be decoded
    /// is moved aside and reported as missing; a file that exists but cannot be read throws.
    func read<T: Decodable>(_ type: T.Type, from url: URL, report: (ReadReport) -> Void = { _ in }) throws -> T? {
        try read(from: url, report: report) { data in
            DecodedDocument(value: try Self.makeDecoder().decode(type, from: data), skippedEntries: 0)
        }
    }

    /// The document as `decode` builds it, or `nil` when there is no file. `decode` reports the entries it left out.
    ///
    /// A file that cannot be decoded at all is moved aside. When entries were left out, the original bytes are first
    /// kept under a quarantine name, once: a copy identical to one already kept is not made again. `report` is told
    /// what was left out, whichever happened.
    func read<Value>(from url: URL, report: (ReadReport) -> Void = { _ in },
                     decode: (Data) throws -> DecodedDocument<Value>) throws -> Value? {
        guard let data = try readBytes(from: url) else { return nil }
        let decoded: DecodedDocument<Value>
        do {
            decoded = try decode(data)
        } catch {
            CupoLog.storage.event(.fault, "storage.decodeFailed", detail: url.lastPathComponent)
            guard mayChangeFiles else { throw PersistenceError.unreadable(url.lastPathComponent) }
            try quarantine(url)
            report(ReadReport(skippedEntries: 0, quarantined: true))
            return nil
        }
        if decoded.skippedEntries > 0 {
            // The copy comes first: a notice must not claim a copy that could not be kept.
            if mayChangeFiles {
                try keepCopy(of: data, of: url)
            }
            report(ReadReport(skippedEntries: decoded.skippedEntries, quarantined: false, keptCopy: mayChangeFiles))
        }
        return decoded.value
    }

    /// The bytes of the file at `url`, or `nil` when there is no such file. A file that exists but cannot be read throws.
    func readBytes(from url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch {
            // The bytes are requested directly rather than checked with `fileExists`, which answers "no" for
            // a file inside a folder Cupo cannot search. That would hide a document that is there.
            if Self.isMissingFile(error) { return nil }
            Self.logger.error("Could not read \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .private)")
            throw PersistenceError.unreadable(url.lastPathComponent)
        }
    }

    /// Encodes `value` and atomically replaces the file at `url`, creating its folder when needed.
    func write<T: Encodable>(_ value: T, to url: URL) throws {
        guard mayChangeFiles else { throw PersistenceError.protectedFolder }
        let data: Data
        do {
            data = try Self.makeEncoder().encode(value)
        } catch {
            throw PersistenceError.unwritable(url.lastPathComponent)
        }
        try writeBytes(data, to: url)
    }

    /// Atomically replaces the file at `url` with `data`, creating its folder when needed. The temporary file and the
    /// finished document are both owner-only.
    func writeBytes(_ data: Data, to url: URL) throws {
        let name = url.lastPathComponent
        guard mayChangeFiles else { throw PersistenceError.protectedFolder }
        try ensureDirectory(url.deletingLastPathComponent())
        do {
            try SecureFileWrite.write(data, to: url)
        } catch {
            Self.logger.error("Could not write \(name, privacy: .public): \(error.localizedDescription, privacy: .private)")
            throw PersistenceError.unwritable(name)
        }
    }

    /// Appends `data` to the file at `url`, creating the file (owner-only) and its folder when needed. When the file
    /// does not end with a line break, a torn earlier write, one line break is written first, so that the new data
    /// starts a line of its own.
    func appendBytes(_ data: Data, to url: URL) throws {
        let name = url.lastPathComponent
        guard mayChangeFiles else { throw PersistenceError.protectedFolder }
        try ensureDirectory(url.deletingLastPathComponent())
        do {
            if !FileManager.default.fileExists(atPath: url.path) {
                guard FileManager.default.createFile(atPath: url.path, contents: nil,
                                                     attributes: [.posixPermissions: NSNumber(value: 0o600)]) else {
                    throw PersistenceError.unwritable(name)
                }
            }
            // The mode is enforced before appending too: a file that an earlier version or another tool left readable
            // must not keep its wider permissions just because this call appends instead of replacing it.
            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o600)],
                                                  ofItemAtPath: url.path)
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            let end = try handle.seekToEnd()
            var payload = data
            if end > 0, try Self.lastByte(of: url, offset: end - 1) != UInt8(ascii: "\n") {
                payload = Data([UInt8(ascii: "\n")]) + data
            }
            try handle.write(contentsOf: payload)
        } catch let error as PersistenceError {
            throw error
        } catch {
            Self.logger.error("Could not append to \(name, privacy: .public): \(error.localizedDescription, privacy: .private)")
            throw PersistenceError.unwritable(name)
        }
    }

    /// The byte at `offset` of the file at `url`.
    private static func lastByte(of url: URL, offset: UInt64) throws -> UInt8? {
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }
        try reader.seek(toOffset: offset)
        return try reader.read(upToCount: 1)?.first
    }

    /// Deletes the file at `url`. A file that is already gone is not an error.
    func remove(_ url: URL) throws {
        guard mayChangeFiles else { throw PersistenceError.protectedFolder }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            if Self.isMissingFile(error) { return }
            Self.logger.error("Could not delete \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .private)")
            throw PersistenceError.unremovable(url.lastPathComponent)
        }
    }

    /// Replaces the document at `url`. The existing file is read first, so an undecodable one is moved aside
    /// instead of being overwritten, and an unreadable one stops the save with its bytes untouched.
    func replace<T: Codable>(_ value: T, at url: URL) throws {
        _ = try read(T.self, from: url)
        try write(value, to: url)
    }

    /// `replace` for a document read entry by entry: the file is read with `decode` first, under the same rules.
    func replace<T: Encodable, Old>(_ value: T, at url: URL, decode: (Data) throws -> DecodedDocument<Old>) throws {
        _ = try read(from: url, decode: decode)
        try write(value, to: url)
    }

    /// Throws `PersistenceError.foreignDocument` when the file at `url` is a non-empty JSON object that `owns` rejects,
    /// so a save never replaces another tool’s file. A missing file, a file that is not a JSON object and an empty object
    /// are left to the ordinary rules: none of them holds anything a save could destroy.
    func refuseForeignObject(at url: URL, owns: (JSONValue) -> Bool) throws {
        guard let data = try? Data(contentsOf: url),
              let document = try? JSONValue.parse(data),
              let members = document.objectValue,
              !members.isEmpty else {
            return
        }
        guard owns(document) else {
            throw PersistenceError.foreignDocument(url.lastPathComponent)
        }
    }

    /// `true` when the system reports that no file exists at the path. A file that exists but cannot be
    /// reached is a different error and must not be mistaken for a missing one.
    private static func isMissingFile(_ error: Error) -> Bool {
        guard let cocoaError = error as? CocoaError else { return false }
        return cocoaError.code == .fileNoSuchFile || cocoaError.code == .fileReadNoSuchFile
    }

    /// Creates `url` and any missing parent folders with mode 0700. Folders that exist are left alone.
    func ensureDirectory(_ url: URL) throws {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else {
                throw PersistenceError.unwritable(url.lastPathComponent)
            }
            return
        }
        let parent = url.deletingLastPathComponent()
        if parent.path != url.path {
            try ensureDirectory(parent)
        }
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: NSNumber(value: 0o700)])
            try fileManager.setAttributes([.posixPermissions: NSNumber(value: 0o700)], ofItemAtPath: url.path)
        } catch {
            throw PersistenceError.unwritable(url.lastPathComponent)
        }
    }

    /// Moves an undecodable file aside under its quarantine name. Never overwrites an earlier quarantine.
    private func quarantine(_ url: URL) throws {
        let target = try quarantineURL(for: url)
        do {
            try FileManager.default.moveItem(at: url, to: target)
        } catch {
            throw PersistenceError.quarantineFailed(url.lastPathComponent)
        }
        CupoLog.storage.event(.error, "storage.quarantined", detail: url.lastPathComponent)
        Self.logger.error("Moved an undecodable file aside: \(url.lastPathComponent, privacy: .public)")
    }

    /// Keeps a copy of a document with undecodable entries, so that its bytes survive the next save. A copy that already
    /// holds exactly these bytes is kept, and no second one is made. Throws when no copy can be kept, including when an
    /// existing copy cannot be made owner-only.
    private func keepCopy(of data: Data, of url: URL) throws {
        let name = url.lastPathComponent
        if let existing = quarantineCopy(of: data, of: url) {
            do {
                try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o600)],
                                                      ofItemAtPath: existing.path)
            } catch {
                throw PersistenceError.copyFailed(name)
            }
            return
        }
        guard let target = try? quarantineURL(for: url) else {
            throw PersistenceError.copyFailed(name)
        }
        do {
            let descriptor = open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard descriptor >= 0 else {
                throw PersistenceError.copyFailed(name)
            }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            do {
                try handle.write(contentsOf: data)
                try handle.close()
                try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: target.path)
            } catch {
                try? handle.close()
                try? FileManager.default.removeItem(at: target)
                throw error
            }
        } catch {
            throw PersistenceError.copyFailed(name)
        }
        Self.logger.error("Kept a copy of a document with undecodable entries: \(name, privacy: .public)")
    }

    /// The quarantined file of `url` that already holds exactly `data`, if there is one.
    private func quarantineCopy(of data: Data, of url: URL) -> URL? {
        let folder = url.deletingLastPathComponent()
        let prefix = url.lastPathComponent + ".corrupt-"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(prefix) {
            let candidate = folder.appendingPathComponent(name)
            if (try? Data(contentsOf: candidate)) == data {
                return candidate
            }
        }
        return nil
    }

    /// The first free `<name>.corrupt-<unix seconds>` path beside `url`. Two copies within the same second get a counter.
    private func quarantineURL(for url: URL) throws -> URL {
        let name = url.lastPathComponent
        let folder = url.deletingLastPathComponent()
        let stamp = Self.unixSeconds(clock())
        for attempt in 0..<Self.maxQuarantineNames {
            let suffix = attempt == 0 ? "" : "-\(attempt + 1)"
            let target = folder.appendingPathComponent("\(name).corrupt-\(stamp)\(suffix)")
            if !FileManager.default.fileExists(atPath: target.path) {
                return target
            }
        }
        throw PersistenceError.quarantineFailed(name)
    }

    private static func unixSeconds(_ date: Date) -> Int {
        Int(exactly: date.timeIntervalSince1970.rounded(.down)) ?? 0
    }

    /// Dates are stored as seconds since 1970, so `timeIntervalSince1970` survives a round trip exactly; a date
    /// built from reference-date arithmetic can move by under a microsecond. Non-finite numbers are written as
    /// strings so one odd value cannot make a whole document unsaveable.
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return encoder
    }

    /// The encoder of one line of a line-delimited file: the same conventions as `makeEncoder`, but on a single line.
    static func makeLineEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return encoder
    }

    /// The decoder that reads what `makeEncoder` writes. Shared with the entry-by-entry decoders.
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return decoder
    }
}
