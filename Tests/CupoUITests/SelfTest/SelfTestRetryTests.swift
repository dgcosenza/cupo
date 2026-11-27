#if DEBUG
import Testing
@testable import CupoUI

@Suite("Self-test retries and blocked steps")
struct SelfTestRetryTests {
    @Test("A step that ran with the focus held is final, whatever it found")
    func heldFocusIsFinal() {
        #expect(SelfTestRetry.shouldRetry(attempt: 1, focusHeld: true) == false)
        #expect(SelfTestRetry.shouldRetry(attempt: 3, focusHeld: true) == false)
    }

    @Test("A disturbed step is attempted again up to two more times, and then no more")
    func retriesAreLimited() {
        #expect(SelfTestRetry.maximumAttempts == 3)
        #expect(SelfTestRetry.shouldRetry(attempt: 1, focusHeld: false))
        #expect(SelfTestRetry.shouldRetry(attempt: 2, focusHeld: false))
        #expect(SelfTestRetry.shouldRetry(attempt: 3, focusHeld: false) == false)
    }

    @Test("A step is blocked only by an earlier step that was inconclusive, never by one that failed or passed")
    func blockedOnlyByInconclusive() {
        let statuses: [Int: SelfTestStatus] = [1: .passed, 2: .inconclusive, 3: .failed]
        #expect(SelfTestRetry.isBlocked(by: [2], statuses: statuses))
        #expect(SelfTestRetry.isBlocked(by: [1, 2], statuses: statuses))
        #expect(SelfTestRetry.isBlocked(by: [3], statuses: statuses) == false)
        #expect(SelfTestRetry.isBlocked(by: [1], statuses: statuses) == false)
        #expect(SelfTestRetry.isBlocked(by: [], statuses: statuses) == false)
        #expect(SelfTestRetry.isBlocked(by: [9], statuses: statuses) == false, "a step not yet run blocks nothing")
    }
}
#endif
