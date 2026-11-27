import Foundation
import Testing
@testable import CupoCore

@Suite struct LiveFileAccessRangeTests {
    /// Runs `body` with a fresh folder under the system temporary directory, removed afterwards.
    private func withFolder<T>(_ body: (URL) throws -> T) throws -> T {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-live-files-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try body(folder)
    }

    @Test func theSizeIsTheByteCountAndAMissingFileHasNone() throws {
        try withFolder { folder in
            let file = folder.appendingPathComponent("log.jsonl")
            try Data("héllo\n".utf8).write(to: file)
            #expect(LiveFileAccess().fileSize(of: file) == UInt64(Data("héllo\n".utf8).count))
            #expect(LiveFileAccess().fileSize(of: folder.appendingPathComponent("missing.jsonl")) == nil)
        }
    }

    @Test func theSizeFollowsASymbolicLink() throws {
        try withFolder { folder in
            let target = folder.appendingPathComponent("target.jsonl")
            try Data("abcdef".utf8).write(to: target)
            let link = folder.appendingPathComponent("link.jsonl")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
            #expect(LiveFileAccess().fileSize(of: link) == 6)
        }
    }

    @Test func aRangedReadReturnsOnlyTheRequestedBytes() throws {
        try withFolder { folder in
            let file = folder.appendingPathComponent("log.jsonl")
            try Data("0123456789".utf8).write(to: file)
            let middle = try LiveFileAccess().read(from: file, offset: 3, maxLength: 4)
            #expect(String(decoding: middle, as: UTF8.self) == "3456")
        }
    }

    @Test func aRangedReadStopsAtTheEndAndIsEmptyPastIt() throws {
        try withFolder { folder in
            let file = folder.appendingPathComponent("log.jsonl")
            try Data("0123456789".utf8).write(to: file)
            let tail = try LiveFileAccess().read(from: file, offset: 8, maxLength: 100)
            #expect(String(decoding: tail, as: UTF8.self) == "89")
            let past = try LiveFileAccess().read(from: file, offset: 10, maxLength: 5)
            #expect(past.isEmpty)
            let nothing = try LiveFileAccess().read(from: file, offset: 0, maxLength: 0)
            #expect(nothing.isEmpty)
        }
    }

    @Test func aRangedReadOfAMissingFileThrows() throws {
        try withFolder { folder in
            let missing = folder.appendingPathComponent("missing.jsonl")
            #expect(throws: (any Error).self) { try LiveFileAccess().read(from: missing, offset: 0, maxLength: 10) }
        }
    }
}
