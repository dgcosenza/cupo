import Foundation

extension HelperConfinement {
    /// The sandbox profile that confines a command, or `nil` when no protected folder is left to protect.
    ///
    /// A protected folder is left out when a path the command needs is that folder or lies inside it, under either of its
    /// spellings: the executable (physical spelling), every absolute or `NAME=/absolute/path` argument (physical spelling),
    /// and the destination of every symbolic link that is a direct child of `home`, unless the link is itself a protected
    /// folder or lies inside one. The profile allows everything and then denies reading the data of, and changing anything
    /// in, each folder that remains.
    func profile(forExecutable executable: URL, arguments: [String], home: URL,
                 fileManager: FileManager = .default) -> String? {
        let protectedLocations = protectedDirectories.flatMap { folder in
            [HelperPaths.canonical(folder.path), HelperPaths.location(of: folder.path)]
        }
        let needed = Self.neededPaths(executable: executable, arguments: arguments, home: home,
                                      protectedLocations: protectedLocations, fileManager: fileManager)
        var remaining: [String] = []
        for folder in protectedDirectories {
            let path = HelperPaths.canonical(folder.path)
            guard !remaining.contains(path), !Self.isNeeded(folder, by: needed) else { continue }
            remaining.append(path)
        }
        guard !remaining.isEmpty else { return nil }
        return Self.profileHeader + remaining.map(Self.denyRules).joined()
    }

    /// Allows everything; the deny rules that follow take back the protected folders.
    private static let profileHeader = "(version 1)(allow default)"

    /// The paths a command needs, in physical spelling: its executable, every absolute or `NAME=/absolute/path` argument,
    /// and the destination of each symbolic link that is a direct child of home and is not a protected folder itself.
    private static func neededPaths(executable: URL, arguments: [String], home: URL, protectedLocations: [String],
                                    fileManager: FileManager) -> [String] {
        [HelperPaths.resolved(executable.path)]
            + HelperPaths.namedPaths(in: arguments).map(HelperPaths.resolved)
            + HelperPaths.linkDestinations(in: home, fileManager: fileManager, protectedLocations: protectedLocations)
    }

    /// `true` when a needed path lies in `folder`, judged by both spellings of the folder. The canonical spelling matters
    /// for a path the command gives as it is written, and the physical one for a folder reached through a link. Both
    /// spellings are then left out together, so no spelling of a needed folder is denied.
    private static func isNeeded(_ folder: URL, by needed: [String]) -> Bool {
        let spellings = [HelperPaths.canonical(folder.path), HelperPaths.resolved(folder.path)]
        return needed.contains { path in
            spellings.contains { HelperPaths.isInside(path, $0) }
        }
    }

    /// The two rules for one folder. Reading the data and changing anything are denied, but metadata stays readable, so a
    /// tool’s “does this folder still exist?” check keeps answering yes and never prunes its own records.
    private static func denyRules(for path: String) -> String {
        // A backslash is escaped first, so that the backslashes added for double quotes are not escaped again.
        let escaped = path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "(deny file-read-data (subpath \"\(escaped)\") (with no-report))"
            + "(deny file-write* (subpath \"\(escaped)\") (with no-report))"
    }
}
