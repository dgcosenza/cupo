import CoreGraphics
import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Launch options")
struct LaunchOptionsTests {
    private func parse(_ arguments: [String], environment: [String: String] = [:]) -> LaunchOptions {
        LaunchOptions.parse(arguments: arguments, environment: environment)
    }

    @Test("No arguments means live mode on the Overview with the system appearance and default size")
    func defaults() {
        let options = parse([])
        #expect(options.isDemo == false)
        #expect(options.dataDirectory == nil)
        #expect(options.route == .overview)
        #expect(options.appearance == nil)
        #expect(options.windowSize == nil)
        #expect(options.problems.isEmpty)
    }

    @Test("--demo and CUPO_DEMO=1 select demo mode; other environment values do not")
    func demoSwitches() {
        #expect(parse(["--demo"]).isDemo)
        #expect(parse([], environment: ["CUPO_DEMO": "1"]).isDemo)
        #expect(parse([], environment: ["CUPO_DEMO": "0"]).isDemo == false)
        #expect(parse([], environment: ["CUPO_DEMO": "true"]).isDemo == false)
        #expect(parse([], environment: ["CUPO_DEMO": ""]).isDemo == false)
    }

    @Test("--data-dir takes a folder, and a leading tilde is expanded")
    func dataDirectory() {
        let plain = parse(["--data-dir", "/Users/tester/Cupo Data"])
        #expect(plain.dataDirectory?.lastPathComponent == "Cupo Data")
        #expect(plain.problems.isEmpty)

        let tilde = parse(["--data-dir", "~/Cupo Data"])
        #expect(tilde.dataDirectory?.lastPathComponent == "Cupo Data")
        #expect(tilde.dataDirectory?.path.hasPrefix("~") == false)
    }

    @Test("A --data-dir with no usable value is reported and ignored")
    func badDataDirectory() {
        let missing = parse(["--data-dir"])
        #expect(missing.dataDirectory == nil)
        #expect(missing.problems == ["--data-dir needs a folder path."])

        let empty = parse(["--data-dir", ""])
        #expect(empty.dataDirectory == nil)
        #expect(empty.problems.count == 1)

        // Another option is never taken as the folder.
        let followedByOption = parse(["--data-dir", "--demo"])
        #expect(followedByOption.dataDirectory == nil)
        #expect(followedByOption.isDemo)
        #expect(followedByOption.problems.count == 1)
    }

    @Test("Each plain screen name selects its route",
          arguments: [("overview", LaunchOptions.Route.overview), ("add", LaunchOptions.Route.add),
                      ("welcome", LaunchOptions.Route.welcome), ("menubar", LaunchOptions.Route.menubar),
                      ("gallery", LaunchOptions.Route.gallery), ("settings", LaunchOptions.Route.settings(tab: nil))])
    func plainRoutes(name: String, expected: LaunchOptions.Route) {
        let options = parse(["--show", name])
        #expect(options.route == expected)
        #expect(options.problems.isEmpty)
    }

    @Test("agent:<kind> and edit:<kind> name a provider kind", arguments: ProviderKind.allCases)
    func kindRoutes(kind: ProviderKind) {
        let agent = parse(["--show", "agent:\(kind.rawValue)"])
        #expect(agent.route == .agent(kind))
        #expect(agent.problems.isEmpty)

        let edit = parse(["--show", "edit:\(kind.rawValue)"])
        #expect(edit.route == .edit(kind))
        #expect(edit.problems.isEmpty)
    }

    @Test("settings:<tab> accepts each of the five tabs", arguments: LaunchOptions.settingsTabs)
    func settingsTabs(tab: String) {
        let options = parse(["--show", "settings:\(tab)"])
        #expect(options.route == .settings(tab: tab))
        #expect(options.problems.isEmpty)
    }

    @Test("Unknown, empty or incomplete --show values are reported and leave the Overview")
    func badRoutes() {
        let cases: [[String]] = [
            ["--show"],
            ["--show", "nope"],
            ["--show", ""],
            ["--show", "agent:nope"],
            ["--show", "agent:"],
            ["--show", "edit:"],
            ["--show", "settings:bogus"],
            ["--show", "settings:"],
            ["--show", "overview:extra"],
        ]
        for arguments in cases {
            let options = parse(arguments)
            #expect(options.route == .overview, "\(arguments)")
            #expect(options.problems.count == 1, "\(arguments)")
        }
    }

    @Test("--show takes the word after it as its value, but never another option")
    func showDoesNotTakeAnOption() {
        let options = parse(["--show", "--demo"])
        #expect(options.route == .overview)
        #expect(options.isDemo)
        #expect(options.problems == ["--show needs a screen, such as overview."])
    }

    @Test("--appearance accepts light and dark only")
    func appearance() {
        #expect(parse(["--appearance", "light"]).appearance == .light)
        #expect(parse(["--appearance", "dark"]).appearance == .dark)

        for value in ["Dark", "blue", ""] {
            let options = parse(["--appearance", value])
            #expect(options.appearance == nil, "\(value)")
            #expect(options.problems.count == 1, "\(value)")
        }
        let missing = parse(["--appearance"])
        #expect(missing.appearance == nil)
        #expect(missing.problems.count == 1)
    }

    @Test("--window-size takes two positive, finite numbers joined by x")
    func windowSize() {
        #expect(parse(["--window-size", "800x560"]).windowSize == CGSize(width: 800, height: 560))
        #expect(parse(["--window-size", "1080.5x720"]).windowSize == CGSize(width: 1080.5, height: 720))
    }

    @Test("Malformed window sizes are reported and ignored",
          arguments: ["800", "0x560", "800x0", "-5x10", "axb", "NaNx10", "infx10", "800X560", "800x560x1", "800x"])
    func badWindowSize(text: String) {
        let options = parse(["--window-size", text])
        #expect(options.windowSize == nil)
        #expect(options.problems == ["--window-size takes a size such as 800x560."])
    }

    @Test("An unknown option is reported, while system-supplied single-dash words are ignored")
    func unknownOptions() {
        let unknown = parse(["--bogus"])
        #expect(unknown.problems == ["Unknown option --bogus was ignored."])
        #expect(parse(["-psn_0_12345"]).problems.isEmpty)
        #expect(parse(["-NSDocumentRevisionsDebugMode", "YES"]).problems.isEmpty)
    }

    @Test("Every argument together, with the environment, parses to the matching fields")
    func combination() {
        let options = parse(
            ["--demo", "--show", "agent:claudeCode", "--appearance", "dark", "--window-size", "800x560", "--data-dir", "/tmp/cupo"],
            environment: [:]
        )
        #expect(options.isDemo)
        #expect(options.route == .agent(.claudeCode))
        #expect(options.appearance == .dark)
        #expect(options.windowSize == CGSize(width: 800, height: 560))
        #expect(options.dataDirectory?.lastPathComponent == "cupo")
        #expect(options.problems.isEmpty)
    }

    @Test("The environment demo switch combines with a route")
    func environmentAndRoute() {
        let options = parse(["--show", "add"], environment: ["CUPO_DEMO": "1"])
        #expect(options.isDemo)
        #expect(options.route == .add)
    }

    @Test("A repeated --show keeps its last value, and a valid option after a bad one still applies")
    func repetition() {
        #expect(parse(["--show", "add", "--show", "gallery"]).route == .gallery)
        let mixed = parse(["--show", "nope", "--appearance", "dark"])
        #expect(mixed.route == .overview)
        #expect(mixed.appearance == .dark)
        #expect(mixed.problems.count == 1)
    }
}
