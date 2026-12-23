import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Agent identity")
struct AgentIdentityTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("An account made from a template takes the template’s name, vendor, icon, tint and usage page")
    func templateAccountTakesTheTemplate() {
        let account = AgentTemplateDraft.make(AgentTemplateCatalog.cursor, existing: [], now: now)
        let identity = AgentIdentity.make(for: account)
        #expect(identity.displayName == "Cursor")
        #expect(identity.vendor == "Anysphere")
        #expect(identity.bundleIdentifiers == ["com.todesktop.230313mzl4w4u92"])
        #expect(identity.fallbackSymbol == "cursorarrow.rays")
        #expect(identity.tintHex == "#6B7280")
        #expect(identity.usagePageURL == URL(string: "https://cursor.com/dashboard"))
        #expect(identity.template == AgentTemplateCatalog.cursor)
    }

    @Test("A template’s window summary lists its window titles")
    func templateWindowSummary() {
        #expect(AgentIdentity.make(template: AgentTemplateCatalog.chatGPT).windowSummary == "3-hour window · Weekly")
        #expect(AgentIdentity.make(template: AgentTemplateCatalog.cursor).windowSummary == "Included usage")
    }

    @Test("A hand-maintained account with no template is the custom agent")
    func customAgent() {
        let account = AgentAccount(name: "Mine", provider: .manual)
        let identity = AgentIdentity.make(for: account)
        #expect(identity.displayName == "Custom Agent")
        #expect(identity.vendor == "Manual entry")
        #expect(identity.usagePageURL == nil)
        #expect(identity.template == nil)
    }

    @Test("A template identifier the catalog no longer holds leaves the account with the custom agent’s identity")
    func unknownTemplateIsCustom() {
        let account = AgentAccount(name: "Old", provider: .manual, settings: [ProviderSettingKey.templateID: "retired-tool"])
        #expect(AgentIdentity.make(for: account) == AgentIdentity.make(kind: .manual))
    }

    @Test("A blank template identifier is no template")
    func blankTemplateIsNoTemplate() {
        let account = AgentAccount(name: "Blank", provider: .manual, settings: [ProviderSettingKey.templateID: "   "])
        #expect(AgentIdentity.make(for: account) == AgentIdentity.make(kind: .manual))
    }

    @Test("Only a hand-maintained account can be made from a template, so a provider keeps its own identity")
    func templateIdentifierIgnoredForProviders() {
        let account = AgentAccount(name: "Claude", provider: .claudeCode, settings: [ProviderSettingKey.templateID: "cursor"])
        #expect(AgentIdentity.make(for: account) == AgentIdentity.make(kind: .claudeCode))
    }

    @Test("A provider’s identity is its catalog descriptor")
    func kindIdentityMatchesCatalog() {
        let identity = AgentIdentity.make(kind: .codex)
        let descriptor = ProviderCatalog.descriptor(for: .codex)
        #expect(identity.displayName == descriptor.displayName)
        #expect(identity.vendor == descriptor.vendor)
        #expect(identity.bundleIdentifiers == descriptor.appBundleIdentifiers)
        #expect(identity.fallbackSymbol == descriptor.fallbackSymbol)
        #expect(identity.mark == descriptor.mark)
        #expect(identity.tintHex == descriptor.tintHex)
        #expect(identity.usagePageURL == descriptor.usagePageURL)
    }

    @Test("Grok Build carries xAI’s mark and Muse Code carries Meta Muse’s mark; providers without one carry none")
    func marksComeFromDescriptorsOnly() {
        #expect(AgentIdentity.make(kind: .grokBuild).mark == .xAI)
        #expect(AgentIdentity.make(kind: .museCode).mark == .metaMuse)
        #expect(AgentIdentity.make(kind: .codex).mark == nil)
        #expect(AgentIdentity.make(template: AgentTemplateCatalog.cursor).mark == nil)
    }
}
