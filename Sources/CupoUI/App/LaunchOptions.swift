import CoreGraphics
import Foundation
import CupoCore

/// What the launch arguments and environment ask for: demo mode, the screen to show, and the visual-check overrides.
///
/// Parsing is pure. A malformed or unknown option is recorded in `problems` and otherwise ignored, so a typo cannot
/// stop the app from starting; the executable writes the problems to standard error.
public struct LaunchOptions: Equatable, Sendable {
    /// The appearance that `--appearance` forces on the whole app.
    public enum Appearance: String, Equatable, Sendable {
        case light
        case dark
    }

    /// The screen that `--show` selects when the app opens.
    public enum Route: Equatable, Sendable {
        case overview
        case agent(ProviderKind)
        case add
        case edit(ProviderKind)
        /// The Update Usage sheet of the first agent of that kind, when the kind is tracked by hand.
        case update(ProviderKind)
        case welcome
        /// `tab` is one of `LaunchOptions.settingsTabs`, or `nil` for the first tab.
        case settings(tab: String?)
        case menubar
        case gallery
        /// The New Agents Found sheet: the agents this version can track that the user was not yet offered.
        case newAgents
        /// The Agents on This Mac sheet of "Scan for Agents…": the agents on this Mac that have no account yet.
        case scan
        /// The motion section of the component gallery on its own: the button styles and the symbol roles.
        case galleryMotion
    }

    /// The tabs that `--show settings:<tab>` accepts, in the order the Settings window shows them.
    public static let settingsTabs = ["general", "menubar", "notifications", "privacy", "about"]

    /// `true` for `--demo` or `CUPO_DEMO=1`: synthetic data in memory, never the user’s real accounts.
    public var isDemo: Bool
    /// The folder from `--data-dir`, or `nil` for the default folder.
    public var dataDirectory: URL?
    /// The screen to show, from `--show`. The Overview by default.
    public var route: Route
    /// The forced appearance, from `--appearance`; `nil` follows the system.
    public var appearance: Appearance?
    /// The main window’s content size, from `--window-size`; `nil` keeps the default size.
    public var windowSize: CGSize?
    /// `true` for `--background`: the app never takes focus, and its windows stay behind other applications’ windows.
    /// Visual checks use it so that they never disturb the person at the Mac.
    public var isBackground: Bool
    /// `false` for `--motion off`: every view shows its final state at once. Snapshots use it for a settled frame.
    public var isMotionEnabled: Bool
    /// One English sentence for each argument that was malformed or unknown.
    public var problems: [String]
    #if DEBUG
    /// `true` for `--ui-selftest` in demo mode: the app runs its scripted interface check instead of waiting for input.
    public var runsUISelfTest = false
    /// The file that `--selftest-report` names for the JSON report, or `nil` to write the summary only.
    public var selfTestReportPath: String?
    /// The seconds that `--soak` runs for, or `nil` when the flag is absent. The soak walks the screens and refreshes the
    /// agents, which is what a leak or a growth measurement needs; it is for demo mode only.
    public var soakSeconds: Double?
    #endif

    /// Options with nothing requested: live mode, the Overview, the system appearance, the default window size, a
    /// foreground app and motion on.
    public init(
        isDemo: Bool = false,
        dataDirectory: URL? = nil,
        route: Route = .overview,
        appearance: Appearance? = nil,
        windowSize: CGSize? = nil,
        isBackground: Bool = false,
        isMotionEnabled: Bool = true,
        problems: [String] = []
    ) {
        self.isDemo = isDemo
        self.dataDirectory = dataDirectory
        self.route = route
        self.appearance = appearance
        self.windowSize = windowSize
        self.isBackground = isBackground
        self.isMotionEnabled = isMotionEnabled
        self.problems = problems
    }

    /// Parses the arguments after the program name and the process environment. A repeated option keeps its last value.
    public static func parse(arguments: [String], environment: [String: String]) -> LaunchOptions {
        var options = LaunchOptions(isDemo: environment["CUPO_DEMO"] == "1")
        var reader = ArgumentReader(arguments: arguments)
        while let argument = reader.next() {
            switch argument {
            case "--demo":
                options.isDemo = true
            case "--data-dir":
                if let path = reader.value(), !path.isEmpty {
                    options.dataDirectory = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
                } else {
                    options.problems.append("--data-dir needs a folder path.")
                }
            case "--show":
                if let text = reader.value() {
                    switch route(from: text) {
                    case .success(let route):
                        options.route = route
                    case .failure(let problem):
                        options.problems.append(problem.message)
                    }
                } else {
                    options.problems.append("--show needs a screen, such as overview.")
                }
            case "--appearance":
                if let text = reader.value(), let appearance = Appearance(rawValue: text) {
                    options.appearance = appearance
                } else {
                    options.problems.append("--appearance accepts light or dark.")
                }
            case "--window-size":
                if let text = reader.value(), let size = windowSize(from: text) {
                    options.windowSize = size
                } else {
                    options.problems.append("--window-size takes a size such as 800x560.")
                }
            case "--background":
                options.isBackground = true
            case "--motion":
                switch reader.value() {
                case "on"?:
                    options.isMotionEnabled = true
                case "off"?:
                    options.isMotionEnabled = false
                default:
                    options.problems.append("--motion accepts on or off.")
                }
            #if DEBUG
            case "--soak":
                if let text = reader.value(), let seconds = soakDuration(from: text) {
                    options.soakSeconds = seconds
                } else {
                    options.problems.append("--soak takes a number of seconds from 1 to 3600.")
                }
            case "--ui-selftest":
                options.runsUISelfTest = true
            case "--selftest-report":
                if let path = reader.value(), !path.isEmpty {
                    options.selfTestReportPath = (path as NSString).expandingTildeInPath
                } else {
                    options.problems.append("--selftest-report needs a file path.")
                }
            #endif
            default:
                if argument.hasPrefix("--") {
                    options.problems.append("Unknown option \(argument) was ignored.")
                }
            }
        }
        #if DEBUG
        // The self-test drives the real windows, so it runs only on synthetic data, never on the user's accounts.
        if options.runsUISelfTest && !options.isDemo {
            options.runsUISelfTest = false
            options.problems.append("--ui-selftest runs only with --demo, so that no real account is used.")
        }
        // The soak drives the screens of the app, so it runs only on synthetic data, as the self-test does.
        if options.soakSeconds != nil && !options.isDemo {
            options.soakSeconds = nil
            options.problems.append("--soak runs only with --demo, so that no real account is used.")
        }
        // The self-test needs the app active so that its commands reach the key window, so it ignores --background.
        if options.runsUISelfTest {
            options.isBackground = false
        }
        #endif
        return options
    }

    #if DEBUG
    /// A soak length written as a number of seconds from one to 3,600; `nil` for anything else, including NaN.
    private static func soakDuration(from text: String) -> Double? {
        guard let seconds = Double(text), seconds.isFinite, seconds >= 1.0, seconds <= 3_600.0 else { return nil }
        return seconds
    }
    #endif

    /// A value that `--show` or another option cannot use, with the sentence that tells the user why.
    private struct Problem: Error {
        let message: String
    }

    /// The route named by a `--show` value such as `overview`, `agent:codex` or `settings:privacy`.
    private static func route(from text: String) -> Result<Route, Problem> {
        let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let name = parts[0]
        let detail: String? = parts.count > 1 ? parts[1] : nil
        switch (name, detail) {
        case ("overview", nil):
            return .success(.overview)
        case ("add", nil):
            return .success(.add)
        case ("welcome", nil):
            return .success(.welcome)
        case ("menubar", nil):
            return .success(.menubar)
        case ("gallery", nil):
            return .success(.gallery)
        case ("new-agents", nil):
            return .success(.newAgents)
        case ("scan", nil):
            return .success(.scan)
        case ("gallery", "motion"?):
            return .success(.galleryMotion)
        case ("settings", nil):
            return .success(.settings(tab: nil))
        case ("settings", let tab?):
            guard settingsTabs.contains(tab) else {
                return .failure(Problem(message: "--show settings:<tab> accepts general, menubar, notifications, privacy or about."))
            }
            return .success(.settings(tab: tab))
        case ("agent", let kindName?):
            guard let kind = ProviderKind(rawValue: kindName) else {
                return .failure(Problem(message: "Unknown agent \"\(kindName)\" for --show agent:<kind>."))
            }
            return .success(.agent(kind))
        case ("edit", let kindName?):
            guard let kind = ProviderKind(rawValue: kindName) else {
                return .failure(Problem(message: "Unknown agent \"\(kindName)\" for --show edit:<kind>."))
            }
            return .success(.edit(kind))
        case ("update", let kindName?):
            guard let kind = ProviderKind(rawValue: kindName) else {
                return .failure(Problem(message: "Unknown agent \"\(kindName)\" for --show update:<kind>."))
            }
            return .success(.update(kind))
        default:
            return .failure(Problem(message: "Unknown screen \"\(text)\" for --show."))
        }
    }

    /// A size written as `<width>x<height>` with two positive, finite numbers; `nil` for anything else.
    private static func windowSize(from text: String) -> CGSize? {
        let parts = text.split(separator: "x", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
              let width = Double(parts[0]), let height = Double(parts[1]),
              width.isFinite, height.isFinite, width > 0, height > 0 else {
            return nil
        }
        return CGSize(width: width, height: height)
    }
}

/// Walks the arguments. An option’s value is the word after it, unless that word is another option.
private struct ArgumentReader {
    private let arguments: [String]
    private var index = 0

    init(arguments: [String]) {
        self.arguments = arguments
    }

    /// The next argument, or `nil` at the end.
    mutating func next() -> String? {
        guard index < arguments.count else { return nil }
        defer { index += 1 }
        return arguments[index]
    }

    /// The argument that follows an option, or `nil` when there is none or it is another option.
    mutating func value() -> String? {
        guard index < arguments.count, !arguments[index].hasPrefix("--") else { return nil }
        defer { index += 1 }
        return arguments[index]
    }
}
