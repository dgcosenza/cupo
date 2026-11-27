#if DEBUG
import Testing
import CupoCore
@testable import CupoUI

@Suite("Soak run launch option")
struct LaunchOptionsSoakTests {
    @Test("--soak with a number of seconds in demo mode sets the length of the run")
    func soakInDemoMode() {
        let options = LaunchOptions.parse(arguments: ["--demo", "--soak", "180"], environment: [:])
        #expect(options.soakSeconds == 180)
        #expect(options.problems.isEmpty)
    }

    @Test("--soak outside demo mode is refused, so that the run never touches a real account")
    func soakNeedsDemoMode() {
        let options = LaunchOptions.parse(arguments: ["--soak", "60"], environment: [:])
        #expect(options.soakSeconds == nil)
        #expect(options.problems.count == 1)
    }

    @Test("A soak length outside one second to one hour, or not a number, is refused with a problem")
    func invalidSoakLength() {
        for text in ["0", "-5", "abc", "3601", "nan", "inf"] {
            let options = LaunchOptions.parse(arguments: ["--demo", "--soak", text], environment: [:])
            #expect(options.soakSeconds == nil, "\(text) should be refused")
            #expect(options.problems.isEmpty == false, "\(text) should be reported")
        }
    }

    @Test("--soak with no value is reported, and the rest of the arguments still apply")
    func soakWithoutValue() {
        let options = LaunchOptions.parse(arguments: ["--demo", "--soak", "--background"], environment: [:])
        #expect(options.soakSeconds == nil)
        #expect(options.isBackground)
        #expect(options.problems.isEmpty == false)
    }
}
#endif
