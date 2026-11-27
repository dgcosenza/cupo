import Testing
@testable import CupoUI

@Suite("About version line")
struct AboutVersionTests {
    @Test("A released build shows its version")
    func releasedBuild() {
        #expect(AboutVersion.text(shortVersion: "1.0.0") == "Version 1.0.0")
        #expect(AboutVersion.text(shortVersion: " 1.2 ") == "Version 1.2")
    }

    @Test("A build without a version, or with a blank one, is a development build")
    func developmentBuild() {
        #expect(AboutVersion.text(shortVersion: nil) == "Development build")
        #expect(AboutVersion.text(shortVersion: "") == "Development build")
        #expect(AboutVersion.text(shortVersion: "   ") == "Development build")
    }
}
