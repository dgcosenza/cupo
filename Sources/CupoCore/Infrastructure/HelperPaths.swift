import Foundation

/// The path arithmetic of `HelperConfinement`: two spellings of every path, and containment that compares whole path
/// components. A string prefix is not containment: `/Users/a/Documents2` does not lie inside `/Users/a/Documents`.
///
/// The spellings are the canonical one, which only tidies the text of the path, and the resolved one, which is the
/// physical path the kernel reports. The two differ for a folder reached through a link, and for `/var`, which is a link to
/// `/private/var`. `URL.resolvingSymlinksInPath()` is not used for the resolved spelling: it strips `/private` again, so
/// `/var` would stay `/var`, and the sandbox then matches a different spelling from the one the profile names.
enum HelperPaths {
    /// The path with `.` and empty components removed and `..` applied lexically, without any symbolic link resolved.
    static func canonical(_ path: String) -> String {
        "/" + canonicalComponents(of: path).joined(separator: "/")
    }

    /// The physical path of `path`: every symbolic link resolved, as the kernel reports it (`/var/…` becomes
    /// `/private/var/…`). A path that does not exist yet is resolved through its longest existing ancestor and
    /// keeps the rest of its components.
    static func resolved(_ path: String) -> String {
        let components = canonicalComponents(of: path)
        for count in stride(from: components.count, through: 0, by: -1) {
            guard let physical = physicalPath("/" + components.prefix(count).joined(separator: "/")) else { continue }
            let rest = components.dropFirst(count).joined(separator: "/")
            guard !rest.isEmpty else { return physical }
            return physical.hasSuffix("/") ? physical + rest : physical + "/" + rest
        }
        return canonical(path)
    }

    /// `true` when `path` is `folder` or lies inside it. Both arguments are canonical or resolved paths. Components are
    /// compared without regard to case, as the default macOS file system does, so a tool that names a folder in another
    /// case still counts as needing it.
    static func isInside(_ path: String, _ folder: String) -> Bool {
        let inner = path.split(separator: "/", omittingEmptySubsequences: true)
        let outer = folder.split(separator: "/", omittingEmptySubsequences: true)
        guard inner.count >= outer.count else { return false }
        for (innerComponent, outerComponent) in zip(inner, outer) where innerComponent.lowercased() != outerComponent.lowercased() {
            return false
        }
        return true
    }

    /// The paths a command line names: every argument that is an absolute path, and the value of every `NAME=/absolute/path`
    /// argument (the form in which the Codex bridge passes `CODEX_HOME`). Relative values are not paths a tool is given.
    static func namedPaths(in arguments: [String]) -> [String] {
        arguments.compactMap { argument in
            if argument.hasPrefix("/") {
                return argument
            }
            guard let equals = argument.firstIndex(of: "=") else { return nil }
            let name = argument[..<equals]
            let value = argument[argument.index(after: equals)...]
            guard !name.isEmpty, !name.contains("/"), value.hasPrefix("/") else { return nil }
            return String(value)
        }
    }

    /// The physical location of the entry at `path`: the folder that holds it is resolved, but the entry itself is not
    /// followed. A symbolic link therefore has a location of its own, which is not the location of its destination.
    static func location(of path: String) -> String {
        let components = canonicalComponents(of: path)
        guard let name = components.last else { return canonical(path) }
        let parent = resolved("/" + components.dropLast().joined(separator: "/"))
        return (parent.hasSuffix("/") ? parent : parent + "/") + name
    }

    /// The resolved destination of each symbolic link that is a direct child of `home`, hidden links included. A user who
    /// keeps `~/.codex` inside `~/Documents` needs that folder for the Codex agent to keep working. A link that is itself one
    /// of `protectedLocations`, or lies inside one, gives no destination: the link is a protected folder, so its destination
    /// must stay protected too. Locations are compared in both spellings of the link, as `location(of:)` and `canonical` give them.
    static func linkDestinations(in home: URL, fileManager: FileManager, protectedLocations: [String] = []) -> [String] {
        guard let children = try? fileManager.contentsOfDirectory(at: home, includingPropertiesForKeys: nil, options: []) else {
            return []
        }
        return children.compactMap { child in
            guard (try? fileManager.destinationOfSymbolicLink(atPath: child.path)) != nil else { return nil }
            let ownLocations = [canonical(child.path), location(of: child.path)]
            let isProtected = ownLocations.contains { own in protectedLocations.contains { isInside(own, $0) } }
            return isProtected ? nil : resolved(child.path)
        }
    }

    /// The components of `path` with `.` and empty components dropped and each `..` removed together with the component before it.
    private static func canonicalComponents(of path: String) -> [String] {
        var components: [String] = []
        for component in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch component {
            case ".":
                continue
            case "..":
                if !components.isEmpty {
                    components.removeLast()
                }
            default:
                components.append(String(component))
            }
        }
        return components
    }

    /// The physical path of an existing `path` as `realpath(3)` reports it, or `nil` when nothing exists there.
    private static func physicalPath(_ path: String) -> String? {
        guard let pointer = realpath(path, nil) else { return nil }
        defer { free(pointer) }
        return String(cString: pointer)
    }
}
