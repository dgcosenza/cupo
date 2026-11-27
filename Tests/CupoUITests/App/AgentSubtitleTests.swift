import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Agent card subtitle and status hint")
struct AgentSubtitleTests {
    static let now = Date(timeIntervalSince1970: 1_791_734_000)

    private func snapshot(
        status: SnapshotStatus = .ok,
        source: SnapshotSource = .liveAPI,
        lastSuccess: TimeInterval? = -120,
        dataAsOf: TimeInterval? = nil
    ) -> UsageSnapshot {
        UsageSnapshot(
            accountID: UUID(),
            fetchedAt: Self.now,
            lastSuccessAt: lastSuccess.map { Self.now.addingTimeInterval($0) },
            dataAsOf: dataAsOf.map { Self.now.addingTimeInterval($0) },
            status: status,
            source: source
        )
    }

    private func subtitle(_ snapshot: UsageSnapshot?, isEnabled: Bool = true) -> String {
        AgentSubtitle.make(vendor: "Anthropic", isEnabled: isEnabled, snapshot: snapshot, now: Self.now)
    }

    @Test("A paused agent reads Paused, whatever its snapshot says")
    func paused() {
        #expect(subtitle(snapshot(), isEnabled: false) == "Paused")
    }

    @Test("Before the first reading the vendor stands alone")
    func noSnapshot() {
        #expect(subtitle(nil) == "Anthropic")
    }

    @Test("A live reading shows the vendor and the age of the last success")
    func liveReading() {
        #expect(subtitle(snapshot(lastSuccess: -120)) == "Anthropic · Updated 2m ago")
        #expect(subtitle(snapshot(lastSuccess: -10)) == "Anthropic · Updated just now")
        #expect(subtitle(snapshot(source: .cliBridge, lastSuccess: -120)) == "Anthropic · Updated 2m ago")
    }

    @Test("A failed refresh says when the last good reading was taken")
    func failedWithPriorSuccess() {
        let failed = snapshot(status: .failed("The request timed out."), lastSuccess: -3 * 3600)
        #expect(subtitle(failed) == "Anthropic · Last updated 3h ago")
    }

    @Test("A failed refresh with no earlier success has no reading yet")
    func failedWithoutSuccess() {
        let failed = snapshot(status: .needsAuthentication("Sign in."), lastSuccess: nil)
        #expect(subtitle(failed) == "Anthropic · No reading yet")
    }

    @Test("A local cache names its source and the age of its data")
    func localCache() {
        let cached = snapshot(source: .localCache, lastSuccess: -3 * 3600, dataAsOf: -3 * 3600)
        #expect(subtitle(cached) == "From the app’s local cache · as of 3h ago")
    }

    @Test("A local cache without a data date names only its source")
    func localCacheWithoutDate() {
        let cached = snapshot(source: .localCache, lastSuccess: nil, dataAsOf: nil)
        #expect(subtitle(cached) == "From the app’s local cache")
    }

    @Test("Manual readings and demo data name their source")
    func manualAndDemo() {
        #expect(subtitle(snapshot(source: .manual)) == "Entered by you")
        #expect(subtitle(snapshot(source: .demo)) == "Demo data")
    }

    @Test("The sign-in hint appears only for a sign-in problem, and only when the provider gives one")
    func signInHint() {
        let claude = ProviderCatalog.descriptor(for: .claudeCode)
        #expect(AgentStatusHint.make(for: .needsAuthentication("Sign in."), descriptor: claude) == claude.signInHint)
        #expect(AgentStatusHint.make(for: .failed("Timed out."), descriptor: claude) == nil)
        #expect(AgentStatusHint.make(for: .ok, descriptor: claude) == nil)
        let manual = ProviderCatalog.descriptor(for: .manual)
        #expect(AgentStatusHint.make(for: .needsAuthentication("Sign in."), descriptor: manual) == nil)
    }
}
