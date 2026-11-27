import Testing
@testable import CupoUI

@Suite("About tab text")
struct AboutTextTests {
    @Test("The About tab states, in one sentence, that Cupo is open source under the MIT License")
    func openSourceSentence() {
        #expect(AboutText.openSource == "Cupo is open source, released under the MIT License.")
    }
}
