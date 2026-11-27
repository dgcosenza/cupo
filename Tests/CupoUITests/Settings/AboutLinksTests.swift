import Foundation
import Testing
@testable import CupoUI

@Suite("About tab links")
struct AboutLinksTests {
    @Test("No link is listed while both addresses are unset, so the About tab leaves no gap")
    func nothingWhenUnset() {
        #expect(AboutLinks.visible(sourceCode: nil, supportDevelopment: nil).isEmpty)
    }

    @Test("Only the link whose address is set is listed")
    func onlyTheSetLink() throws {
        let source = try #require(URL(string: "https://example.org/cupo"))
        #expect(AboutLinks.visible(sourceCode: source, supportDevelopment: nil) == [
            AboutLink(title: "Source Code", url: source),
        ])
        let donate = try #require(URL(string: "https://example.org/support"))
        #expect(AboutLinks.visible(sourceCode: nil, supportDevelopment: donate) == [
            AboutLink(title: "Support Development", url: donate),
        ])
    }

    @Test("When both addresses are set, Source Code is listed before Support Development")
    func bothInOrder() throws {
        let source = try #require(URL(string: "https://example.org/cupo"))
        let donate = try #require(URL(string: "https://example.org/support"))
        #expect(AboutLinks.visible(sourceCode: source, supportDevelopment: donate).map(\.title) == [
            "Source Code", "Support Development",
        ])
    }
}
