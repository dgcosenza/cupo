import Foundation

/// Recognizes the agent templates on this Mac (E4.1). Detection is existence checks only: nothing is opened, read or run.
/// A command is looked up with the process runner’s `locate`, which only searches the install folders.
public enum TemplateDetector {
    /// Whether the template is present, with one sentence naming what was found first. The checks run in this order: an
    /// application bundle in `/Applications` or `~/Applications`, a command on the tool search path, a settings folder in the
    /// home folder.
    public static func detect(_ template: AgentTemplate, in environment: ProviderEnvironment) -> DetectionResult {
        if let bundle = template.appNames.first(where: { isInstalledApplication($0, in: environment) }) {
            return .found(String(localized: "\(applicationTitle(bundle)) is installed."))
        }
        if let command = template.commands.first(where: { environment.processes.locate($0) != nil }) {
            return .found(String(localized: "The `\(command)` command is installed."))
        }
        let hasSettings = template.homePaths.contains { path in
            environment.files.fileExists(at: environment.homeDirectory.appendingPathComponent(path))
        }
        if hasSettings {
            return .found(String(localized: "Its settings folder is present."))
        }
        return .notFound(String(localized: "\(template.displayName) was not found on this Mac."))
    }

    /// `true` when the application bundle `bundle` exists in `/Applications` or in the user’s `Applications` folder.
    private static func isInstalledApplication(_ bundle: String, in environment: ProviderEnvironment) -> Bool {
        let folders = [URL(fileURLWithPath: "/Applications"), environment.home("Applications")]
        return folders.contains { folder in
            environment.files.fileExists(at: folder.appendingPathComponent(bundle))
        }
    }

    /// The name of an application bundle without its extension: `Cursor.app` is `Cursor`.
    private static func applicationTitle(_ bundle: String) -> String {
        bundle.hasSuffix(".app") ? String(bundle.dropLast(4)) : bundle
    }
}
