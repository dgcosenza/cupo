import Testing
import CupoCore
@testable import CupoUI

@Suite("Provider gallery")
struct ProviderGalleryTests {
    @Test("The built-in agents come in catalog order, Gemini and GitHub Copilot among them, and the custom agent is not one of them")
    func builtInOrder() {
        #expect(ProviderGalleryLayout.builtInKinds == [
            .claudeCode, .codex, .antigravity, .geminiApp, .geminiCLI, .grokBuild, .grokBot, .openCode, .gitHubCopilot,
            .museCode, .openRouter, .deepSeek, .moonshot, .siliconFlow,
            .synthetic, .deepInfra, .stepFun, .resembleAI, .vercelAIGateway, .zai, .hyperbolic, .xaiPrepaidBalance, .novita,
            .anthropicCostReport, .cartesia, .deepgram, .deeplFree, .deeplPro, .deepseekAccount, .elevenLabs,
            .featherlessCredits, .linkup, .mistralSpendLimit, .moonshotCN, .moonshotInternational, .openRouterCredits,
            .openRouterKey, .poe, .requesty, .revAI, .siliconFlowAccount, .tavily, .venice, .zhipuBigModel,
        ])
        #expect(ProviderGalleryLayout.builtInKinds.contains(.manual) == false)
    }

    @Test("The custom agent comes last in the gallery, after every built-in agent")
    func customAgentLast() {
        #expect(ProviderCatalog.all.last?.kind == .manual)
        #expect(ProviderCatalog.all.dropLast().allSatisfy { $0.kind != .manual })
    }

    @Test("Agents sit two to a row, and an odd one out takes a row of its own")
    func rows() {
        let eight = Array(ProviderGalleryLayout.builtInKinds.prefix(8))
        let eightRows = ProviderGalleryLayout.rows(of: eight)
        #expect(eightRows.count == 4)
        #expect(eightRows.allSatisfy { $0.count == 2 })

        let allBuiltIn = ProviderGalleryLayout.builtInKinds
        #expect(allBuiltIn.count % 2 == 0)
        #expect(ProviderGalleryLayout.rows(of: allBuiltIn).last == [.venice, .zhipuBigModel])

        let five = Array(eight.prefix(5))
        #expect(ProviderGalleryLayout.rows(of: five).last == [.geminiCLI])
        #expect(ProviderGalleryLayout.rows(of: [ProviderKind]()).isEmpty)
    }

    @Test("A badge waits for the check, then says detected when the agent was found and not found otherwise")
    func badges() {
        let results: [ProviderKind: DetectionResult] = [
            .codex: .found("Signed in"),
            .claudeCode: .notFound("Not installed"),
            .geminiApp: .found("The Gemini app is installed on this Mac."),
        ]
        #expect(DetectionBadge.make(detections: nil, kind: .codex) == .checking)
        #expect(DetectionBadge.make(detections: results, kind: .codex) == .detected)
        #expect(DetectionBadge.make(detections: results, kind: .claudeCode) == .notFound)
        #expect(DetectionBadge.make(detections: results, kind: .grokBot) == .notFound)
        #expect(DetectionBadge.make(detections: results, kind: .geminiApp) == .detected)
    }
}
