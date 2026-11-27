import Foundation

/// A temporary folder that one test creates and removes. It stands in for a home folder, so that no test touches the
/// real one. Every name in it is obviously fake.
struct HelperTestScratch {
    /// The folder itself, under the system’s temporary folder.
    let root: URL

    /// Creates a fresh, empty folder with a unique name.
    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-e2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// Removes the folder and everything in it.
    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    /// Creates a folder at `relativePath` below the root, parents included, and returns it.
    @discardableResult
    func folder(_ relativePath: String) throws -> URL {
        let url = root.appending(path: relativePath, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Writes a text file at `relativePath` below the root, creating its folder first, and returns it.
    @discardableResult
    func file(_ relativePath: String, _ text: String) throws -> URL {
        let url = root.appending(path: relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    /// Writes an executable shell script at `relativePath` below the root whose body is `body`, and returns it.
    @discardableResult
    func script(_ relativePath: String, _ body: String) throws -> URL {
        let url = try file(relativePath, "#!/bin/sh\n\(body)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    /// Makes `relativePath` below the root a symbolic link to `destination`.
    func link(_ relativePath: String, to destination: URL) throws {
        let url = root.appending(path: relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: destination)
    }
}
