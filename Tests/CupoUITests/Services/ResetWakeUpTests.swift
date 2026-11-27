import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("When the menu bar and the Dock badge are read again")
struct ResetWakeUpTests {
    private let now = Date(timeIntervalSince1970: 1_791_733_980)

    private func window(resetsAt: Date?) -> QuotaWindow {
        QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.5, resetsAt: resetsAt, duration: 18_000)
    }

    private func snapshot(_ accountID: UUID, _ windows: [QuotaWindow]) -> UsageSnapshot {
        UsageSnapshot(accountID: accountID, fetchedAt: now, lastSuccessAt: now, status: .ok, source: .liveAPI, windows: windows)
    }

    @Test("The next read is at the soonest reset that is still ahead, across every agent")
    func soonestFutureReset() {
        let first = UUID()
        let second = UUID()
        let snapshots = [
            first: snapshot(first, [window(resetsAt: now.addingTimeInterval(100)), window(resetsAt: now.addingTimeInterval(-5))]),
            second: snapshot(second, [window(resetsAt: now.addingTimeInterval(50)), window(resetsAt: nil)]),
        ]
        #expect(ResetWakeUp.next(after: now, snapshots: snapshots) == now.addingTimeInterval(50))
    }

    @Test("A reset at the present moment has already been read, so it schedules nothing")
    func resetAtTheMomentIsNotAWakeUp() {
        let account = UUID()
        let snapshots = [account: snapshot(account, [window(resetsAt: now)])]
        #expect(ResetWakeUp.next(after: now, snapshots: snapshots) == nil)
    }

    @Test("Without any reset ahead, nothing is scheduled")
    func nothingToWaitFor() {
        #expect(ResetWakeUp.next(after: now, snapshots: [:]) == nil)
    }

    @Test("Sleeping until a moment that has passed returns at once, and sleeping until a moment ahead ends at that moment")
    func sleepEndsAtTheMoment() async {
        await ResetWakeUp.sleep(until: now.addingTimeInterval(-10))
        let moment = Date().addingTimeInterval(0.01)
        await ResetWakeUp.sleep(until: moment)
        #expect(Date() >= moment)
    }
}
