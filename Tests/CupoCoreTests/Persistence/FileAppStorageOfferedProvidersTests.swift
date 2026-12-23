import Foundation
import Testing
@testable import CupoCore

/// The record of the agents that were offered to the user is saved with the settings (E2.4). Kinds this version does not
/// know are kept, so that a downgrade loses nothing, and a settings file that holds only this record is Cupo’s.
@Suite struct FileAppStorageOfferedProvidersTests {
    @Test func theOfferRecordSurvivesASaveAndALoadWithUnknownKindsKept() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            var settings = AppSettings()
            settings.offeredProviders = ["codex", "geminiApp", "someKindFromANewerVersion"]

            try storage.saveSettings(settings)
            let loaded = try storage.loadSettings()

            #expect(loaded.offeredProviders == ["codex", "geminiApp", "someKindFromANewerVersion"])
            #expect(loaded.providersNotYetOffered == [.claudeCode, .antigravity, .geminiCLI, .grokBuild, .grokBot, .openCode,
                                                      .gitHubCopilot, .museCode, .openRouter, .deepSeek, .moonshot, .siliconFlow,
                                                      .synthetic, .deepInfra, .stepFun, .resembleAI, .vercelAIGateway, .zai,
                                                      .hyperbolic, .xaiPrepaidBalance, .novita, .anthropicCostReport,
                                                      .cartesia, .deepgram, .deeplFree, .deeplPro, .deepseekAccount,
                                                      .elevenLabs, .featherlessCredits, .linkup, .mistralSpendLimit,
                                                      .moonshotCN, .moonshotInternational, .openRouterCredits,
                                                      .openRouterKey, .poe, .requesty, .revAI, .siliconFlowAccount,
                                                      .tavily, .venice, .zhipuBigModel])
        }
    }

    @Test func aSettingsFileWithOnlyTheOfferRecordIsCupoAndIsReplaced() async throws {
        try await PersistenceFixtures.withFolder { root in
            let storage = PersistenceFixtures.storage(in: root)
            let file = PersistenceFixtures.dataFolder(in: root).appendingPathComponent("settings.json")
            try PersistenceFixtures.plant(Data(#"{"offeredProviders":["codex"]}"#.utf8), at: file)

            try storage.saveSettings(PersistenceFixtures.customizedSettings())
            let loaded = try storage.loadSettings()

            #expect(loaded == PersistenceFixtures.customizedSettings())
        }
    }
}
