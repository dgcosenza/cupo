import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Background and motion launch options")
struct LaunchOptionsBackgroundTests {
    private func parse(_ arguments: [String], environment: [String: String] = [:]) -> LaunchOptions {
        LaunchOptions.parse(arguments: arguments, environment: environment)
    }

    @Test("A launch is in the foreground with motion on unless asked otherwise")
    func defaults() {
        let options = parse([])
        #expect(options.isBackground == false)
        #expect(options.isMotionEnabled)
    }

    @Test("--background keeps the app from taking focus, and it may come before or after other options")
    func backgroundFlag() {
        #expect(parse(["--background"]).isBackground)
        #expect(parse(["--demo", "--show", "overview", "--background"]).isBackground)
        #expect(parse(["--background", "--demo"]).problems.isEmpty)
    }

    @Test("--motion off and --motion on set the motion switch; any other value is reported and ignored")
    func motionSwitch() {
        #expect(parse(["--motion", "off"]).isMotionEnabled == false)
        #expect(parse(["--motion", "on"]).isMotionEnabled)
        #expect(parse(["--motion", "off", "--motion", "on"]).isMotionEnabled, "a repeated option keeps its last value")

        let unknown = parse(["--motion", "maybe"])
        #expect(unknown.isMotionEnabled)
        #expect(unknown.problems == ["--motion accepts on or off."])

        let missing = parse(["--motion"])
        #expect(missing.isMotionEnabled)
        #expect(missing.problems == ["--motion accepts on or off."])
    }

    @Test("--show new-agents selects the New Agents route, and an unknown screen is still reported")
    func newAgentsRoute() {
        let options = parse(["--demo", "--show", "new-agents"])
        #expect(options.route == .newAgents)
        #expect(options.problems.isEmpty)
        #expect(parse(["--show", "new-agent"]).problems == ["Unknown screen \"new-agent\" for --show."])
    }

    @Test("--show gallery:motion selects the motion section alone; any other gallery part is reported")
    func motionGalleryRoute() {
        let options = parse(["--show", "gallery:motion"])
        #expect(options.route == .galleryMotion)
        #expect(options.problems.isEmpty)
        #expect(parse(["--show", "gallery:icons"]).problems == ["Unknown screen \"gallery:icons\" for --show."])
    }

    #if DEBUG
    @Test("The self-test ignores --background, because it needs the app to be active")
    func selfTestIgnoresBackground() {
        let options = parse(["--demo", "--background", "--ui-selftest"])
        #expect(options.runsUISelfTest)
        #expect(options.isBackground == false)

        let plain = parse(["--demo", "--background"])
        #expect(plain.isBackground)
        #expect(plain.runsUISelfTest == false)
    }
    #endif
}
