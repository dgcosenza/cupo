import Testing
import CupoCore
@testable import CupoUI

@Suite("Gallery search and groups")
struct GalleryContentTests {
    @Test("An empty or blank search shows every tile, in catalog order")
    func emptySearchShowsAll() {
        for query in ["", "   "] {
            let content = GalleryContent.make(query: query)
            #expect(content.readAutomatically == ProviderGalleryLayout.builtInKinds)
            #expect(content.trackedByHand == AgentTemplateCatalog.all)
            #expect(content.showsCustom)
            #expect(content.isEmpty == false)
        }
    }

    @Test("A search matches a tile’s name, ignoring case and surrounding white space")
    func searchMatchesName() {
        let content = GalleryContent.make(query: "  CURSOR ")
        #expect(content.trackedByHand == [AgentTemplateCatalog.cursor])
        #expect(content.readAutomatically.isEmpty)
        #expect(content.showsCustom == false)
    }

    @Test("A search matches a tile’s vendor, for built-in agents and templates alike")
    func searchMatchesVendor() {
        #expect(GalleryContent.make(query: "anthropic").readAutomatically == [.claudeCode, .anthropicCostReport])
        #expect(GalleryContent.make(query: "meta").readAutomatically == [.museCode])
        #expect(GalleryContent.make(query: "amazon").trackedByHand == [AgentTemplateCatalog.kiro])
        #expect(GalleryContent.make(query: "OPENAI").readAutomatically == [.codex])
        #expect(GalleryContent.make(query: "openai").trackedByHand == [AgentTemplateCatalog.chatGPT])
    }

    @Test("A search that matches several tiles keeps the order of each group")
    func searchKeepsOrder() {
        let content = GalleryContent.make(query: "code")
        #expect(content.readAutomatically == [.claudeCode, .codex, .openCode, .museCode])
        #expect(content.trackedByHand.map(\.id) == ["qwen-code", "augment"])
        #expect(content.showsCustom == false)
    }

    @Test("The custom agent matches its own name and vendor")
    func searchMatchesCustom() {
        let content = GalleryContent.make(query: "manual")
        #expect(content.showsCustom)
        #expect(content.readAutomatically.isEmpty)
        #expect(content.trackedByHand.isEmpty)
    }

    @Test("A search that matches nothing leaves the gallery empty, so it shows its empty result")
    func noMatchIsEmpty() {
        let content = GalleryContent.make(query: "no such agent")
        #expect(content.isEmpty)
    }

    @Test("A filter matches the name or the vendor, and nothing else")
    func filterRule() {
        #expect(GalleryFilter.matches(query: "", name: "Cursor", vendor: "Anysphere"))
        #expect(GalleryFilter.matches(query: "cur", name: "Cursor", vendor: "Anysphere"))
        #expect(GalleryFilter.matches(query: "sphere", name: "Cursor", vendor: "Anysphere"))
        #expect(GalleryFilter.matches(query: "Summary", name: "Cursor", vendor: "Anysphere") == false)
    }

    @Test("The categories are read automatically, tracked by hand and custom, in that order")
    func categoryOrder() {
        #expect(GalleryCategory.allCases == [.readAutomatically, .trackedByHand, .custom])
    }
}
