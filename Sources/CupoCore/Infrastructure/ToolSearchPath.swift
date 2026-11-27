import Foundation

/// The directories Cupo searches for command-line tools, in priority order.
///
/// A GUI app does not inherit the shell’s PATH, so the usual install locations are listed explicitly.
enum ToolSearchPath {
    /// The search directories for `home`, in priority order. The newest Node.js `bin` under nvm is included when present.
    static func directories(home: URL, fileManager: FileManager = .default) -> [URL] {
        var directories = [URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
                           URL(fileURLWithPath: "/usr/local/bin", isDirectory: true)]
        for relative in [".local/bin", "bin", ".grok/bin", ".npm-global/bin", ".bun/bin",
                         ".volta/bin", ".cargo/bin", "Library/pnpm"] {
            directories.append(home.appendingPathComponent(relative, isDirectory: true))
        }
        if let nodeBinary = newestNodeBinary(home: home, fileManager: fileManager) {
            directories.append(nodeBinary)
        }
        for path in ["/opt/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"] {
            directories.append(URL(fileURLWithPath: path, isDirectory: true))
        }
        return directories
    }

    /// The PATH given to child processes: the search directories followed by the app’s own PATH.
    static func childPATH(home: URL, existing: String?) -> String {
        let entries = directories(home: home).map(\.path) + [existing ?? ""]
        return entries.filter { !$0.isEmpty }.joined(separator: ":")
    }

    /// `true` when `url` names an executable regular file. Directories are never executables here.
    static func isExecutableFile(_ url: URL, fileManager: FileManager = .default) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        return fileManager.isExecutableFile(atPath: url.path)
    }

    /// The `bin` directory of the highest-numbered Node.js version under `~/.nvm`, or `nil` when there is none.
    private static func newestNodeBinary(home: URL, fileManager: FileManager) -> URL? {
        let root = home.appendingPathComponent(".nvm/versions/node", isDirectory: true)
        guard let versions = try? fileManager.contentsOfDirectory(atPath: root.path) else {
            return nil
        }
        let newestFirst = versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        for version in newestFirst {
            let bin = root.appendingPathComponent(version, isDirectory: true)
                .appendingPathComponent("bin", isDirectory: true)
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: bin.path, isDirectory: &isDirectory), isDirectory.boolValue {
                return bin
            }
        }
        return nil
    }
}
