import Testing
@testable import CupoUI

@Suite("The Privacy & Data sandbox paragraph")
struct PrivacyParagraphTests {
    @Test("The paragraph names every folder the confinement keeps the agents’ tools out of")
    func namesEveryProtectedFolder() {
        let text = PrivacyParagraph.sandbox
        for folder in ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "cloud-storage folders"] {
            #expect(text.contains(folder), "the paragraph should name \(folder)")
        }
    }

    @Test("The paragraph uses the typographic apostrophe and says that the files are never touched")
    func typographyAndPromise() {
        #expect(PrivacyParagraph.sandbox.contains("agent’s own command-line tool"))
        #expect(PrivacyParagraph.sandbox.contains("never touches your files"))
        #expect(PrivacyParagraph.sandbox.contains("'") == false)
    }
}
