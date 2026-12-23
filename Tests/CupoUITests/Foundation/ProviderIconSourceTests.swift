import Testing
import CupoCore
@testable import CupoUI

@Suite("Provider icon source")
struct ProviderIconSourceTests {
    private func resolve(
        symbol: String? = nil,
        mark: AgentMark? = nil,
        bundles: [String] = [],
        fallback: String = "cpu",
        existingSymbols: Set<String> = [],
        installed: Set<String> = []
    ) -> ProviderIconSource {
        ProviderIconSource.resolve(
            symbolOverride: symbol,
            mark: mark,
            bundleIdentifiers: bundles,
            fallbackSymbol: fallback,
            symbolExists: { existingSymbols.contains($0) },
            isInstalled: { installed.contains($0) }
        )
    }

    @Test func aValidSymbolOverrideWinsOverAnInstalledApp() {
        let source = resolve(symbol: "bolt.fill", bundles: ["com.example.app"],
                             existingSymbols: ["bolt.fill"], installed: ["com.example.app"])
        #expect(source == .tile(symbol: "bolt.fill"))
    }

    @Test func surroundingSpacesInTheOverrideAreIgnored() {
        let source = resolve(symbol: "  bolt.fill ", existingSymbols: ["bolt.fill"])
        #expect(source == .tile(symbol: "bolt.fill"))
    }

    @Test func aBlankOverrideIsTreatedAsNoOverride() {
        let source = resolve(symbol: "   ", fallback: "cpu", existingSymbols: ["   "])
        #expect(source == .tile(symbol: "cpu"))
    }

    @Test func anOverrideThatIsNotASymbolFallsThroughToTheApp() {
        let source = resolve(symbol: "not.a.symbol", bundles: ["com.example.app"],
                             existingSymbols: [], installed: ["com.example.app"])
        #expect(source == .application(bundleIdentifier: "com.example.app"))
    }

    @Test func theFirstInstalledAppInPreferenceOrderIsUsed() {
        let source = resolve(bundles: ["com.example.a", "com.example.b", "com.example.c"],
                             installed: ["com.example.b", "com.example.c"])
        #expect(source == .application(bundleIdentifier: "com.example.b"))
    }

    @Test func noInstalledAppUsesTheFallbackSymbol() {
        let source = resolve(bundles: ["com.example.a"], fallback: "sparkle", installed: [])
        #expect(source == .tile(symbol: "sparkle"))
    }

    @Test func aProviderWithoutAppsUsesTheFallbackSymbol() {
        let source = resolve(bundles: [], fallback: "hammer.fill")
        #expect(source == .tile(symbol: "hammer.fill"))
    }

    @Test func aMarkIsUsedInsteadOfTheFallbackSymbol() {
        let source = resolve(mark: .xAI, fallback: "hammer.fill")
        #expect(source == .mark(.xAI))
    }

    @Test func anInstalledAppStillWinsOverAMark() {
        let source = resolve(mark: .xAI, bundles: ["com.example.app"], installed: ["com.example.app"])
        #expect(source == .application(bundleIdentifier: "com.example.app"))
    }

    @Test func aValidSymbolOverrideStillWinsOverAMark() {
        let source = resolve(symbol: "bolt.fill", mark: .xAI, existingSymbols: ["bolt.fill"])
        #expect(source == .tile(symbol: "bolt.fill"))
    }

    @Test func theCatalogGrokBuildEntryUsesTheXAIMark() {
        let grokBuild = ProviderCatalog.descriptor(for: .grokBuild)
        let source = ProviderIconSource.resolve(
            symbolOverride: nil,
            mark: grokBuild.mark,
            bundleIdentifiers: grokBuild.appBundleIdentifiers,
            fallbackSymbol: grokBuild.fallbackSymbol,
            symbolExists: { _ in true },
            isInstalled: { _ in false }
        )
        #expect(source == .mark(.xAI))
    }

    @Test func theCatalogMuseCodeEntryUsesTheMetaMuseMark() {
        let museCode = ProviderCatalog.descriptor(for: .museCode)
        let source = ProviderIconSource.resolve(
            symbolOverride: nil,
            mark: museCode.mark,
            bundleIdentifiers: museCode.appBundleIdentifiers,
            fallbackSymbol: museCode.fallbackSymbol,
            symbolExists: { _ in true },
            isInstalled: { _ in false }
        )
        #expect(source == .mark(.metaMuse))
    }

    @Test func theCatalogCodexEntryUsesItsChatAppWhenOnlyThatIsInstalled() {
        let codex = ProviderCatalog.descriptor(for: .codex)
        let source = ProviderIconSource.resolve(
            symbolOverride: nil,
            mark: codex.mark,
            bundleIdentifiers: codex.appBundleIdentifiers,
            fallbackSymbol: codex.fallbackSymbol,
            symbolExists: { _ in true },
            isInstalled: { $0 == "com.openai.chat" }
        )
        #expect(source == .application(bundleIdentifier: "com.openai.chat"))
    }
}

@Suite("Provider icon tint")
struct ProviderIconTintTests {
    @Test func aValidOverrideReplacesTheDefault() {
        let rgb = ProviderIconTint.rgb(override: "#0A84FF", fallback: "#D97757")
        #expect(rgb == HexRGB.parse("#0A84FF"))
    }

    @Test func anInvalidOverrideFallsBackToTheDefault() {
        let rgb = ProviderIconTint.rgb(override: "blue", fallback: "#D97757")
        #expect(rgb == HexRGB.parse("#D97757"))
    }

    @Test func noOverrideUsesTheDefault() {
        let rgb = ProviderIconTint.rgb(override: nil, fallback: "#10A37F")
        #expect(rgb == HexRGB.parse("#10A37F"))
    }

    @Test func aMalformedDefaultFallsBackToTheNeutralTint() {
        let rgb = ProviderIconTint.rgb(override: nil, fallback: "not a colour")
        #expect(rgb == ProviderIconTint.neutralFallback)
    }
}
