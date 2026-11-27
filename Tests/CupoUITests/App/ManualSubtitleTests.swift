import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Subtitle of a hand-maintained agent")
struct ManualSubtitleTests {
    static let now = Date(timeIntervalSince1970: 1_791_734_000)

    /// A snapshot of a hand-maintained agent whose usage was last entered `enteredAt` seconds from `now`, or never.
    private func snapshot(enteredAt: TimeInterval?) -> UsageSnapshot {
        UsageSnapshot(
            accountID: UUID(),
            fetchedAt: Self.now,
            lastSuccessAt: Self.now,
            dataAsOf: enteredAt.map { Self.now.addingTimeInterval($0) },
            status: .ok,
            source: .manual
        )
    }

    private func subtitle(_ snapshot: UsageSnapshot?, isEnabled: Bool = true) -> String {
        AgentSubtitle.make(vendor: "Google", isEnabled: isEnabled, snapshot: snapshot, now: Self.now)
    }

    @Test("The subtitle names when the usage was entered, as an age")
    func namesTheEntryTime() {
        #expect(subtitle(snapshot(enteredAt: -3 * 3_600)) == "Entered by you · 3h ago")
        #expect(subtitle(snapshot(enteredAt: -10)) == "Entered by you · just now")
    }

    @Test("Before anything is entered the subtitle names only the source")
    func nothingEnteredYet() {
        #expect(subtitle(snapshot(enteredAt: nil)) == "Entered by you")
    }

    @Test("A paused hand-maintained agent reads Paused, whatever its figures say")
    func paused() {
        #expect(subtitle(snapshot(enteredAt: -3 * 3_600), isEnabled: false) == "Paused")
    }
}
