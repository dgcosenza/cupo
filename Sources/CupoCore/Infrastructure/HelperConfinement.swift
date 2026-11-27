import Foundation
import os

/// Keeps the command-line tools Cupo starts away from the user’s personal folders.
///
/// Every tool runs under `sandbox-exec` with a profile that refuses to read, list or change anything in the protected
/// folders. macOS holds Cupo responsible for what a tool that it starts touches, so a tool that tidies its own files in
/// `~/Downloads` would make the system ask the user for access on Cupo’s behalf. A folder that a tool legitimately needs
/// stays out of the profile; see `profile(forExecutable:arguments:home:fileManager:)`.
struct HelperConfinement: Sendable, Equatable {
    /// Folders whose contents a tool may not open or list and in which it may change nothing.
    var protectedDirectories: [URL]
    /// The system tool that applies the profile.
    var launcher: URL

    /// The sandbox launcher that ships with macOS. It applies a profile given on its command line.
    static let defaultLauncher = URL(fileURLWithPath: "/usr/bin/sandbox-exec")

    /// The personal folders under the home folder, relative to it, in the order the profile lists them.
    static let personalFolderNames = [
        "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures",
        "Library/Mobile Documents", "Library/CloudStorage",
    ]

    /// Logs the missing launcher once per process. A static constant is initialized exactly once, even when several
    /// threads reach it together, so the error is never repeated for every tool that is started.
    private static let missingLauncherReported: Bool = {
        confinementLogger.error("The sandbox launcher is missing or is not an executable file. Command-line tools run without confinement.")
        return true
    }()

    /// Creates a confinement that protects `protectedDirectories` through `launcher`.
    init(protectedDirectories: [URL], launcher: URL = HelperConfinement.defaultLauncher) {
        self.protectedDirectories = protectedDirectories
        self.launcher = launcher
    }

    /// The confinement Cupo uses for `home`: every personal folder under it, in its literal spelling and, when that
    /// differs, in its physical spelling with symbolic links resolved. A folder that does not exist yet is listed too.
    /// Resolution goes through `realpath(3)`, so `fileManager` is not used; the parameter matches the other functions.
    static func standard(home: URL, fileManager: FileManager = .default) -> HelperConfinement {
        var folders: [URL] = []
        var seen = Set<String>()
        for name in personalFolderNames {
            let literal = HelperPaths.canonical(home.path + "/" + name)
            for path in [literal, HelperPaths.resolved(literal)] where seen.insert(path).inserted {
                folders.append(URL(fileURLWithPath: path, isDirectory: true))
            }
        }
        return HelperConfinement(protectedDirectories: folders)
    }

    /// The command line that starts `executable` confined by this confinement: the launcher with the profile, then the
    /// executable and its arguments. The command comes back unchanged when the executable is not an executable file, so
    /// that a missing tool still fails to start as it did before. It also comes back unchanged when no folder is left to
    /// protect, or when the launcher is not an executable file: the tool then runs unconfined, which is better than
    /// losing its reading.
    func command(executable: URL, arguments: [String], home: URL,
                 fileManager: FileManager = .default) -> (executable: URL, arguments: [String]) {
        let unchanged = (executable: executable, arguments: arguments)
        guard ToolSearchPath.isExecutableFile(executable, fileManager: fileManager) else {
            return unchanged
        }
        guard ToolSearchPath.isExecutableFile(launcher, fileManager: fileManager) else {
            _ = Self.missingLauncherReported
            return unchanged
        }
        guard let profile = profile(forExecutable: executable, arguments: arguments, home: home, fileManager: fileManager) else {
            return unchanged
        }
        return (launcher, ["-p", profile, executable.path] + arguments)
    }
}

/// The log of the confinement. Its messages never contain a profile, a path under the home folder or an argument.
private let confinementLogger = Logger(subsystem: "net.fnxlabs.cupo", category: "process")
