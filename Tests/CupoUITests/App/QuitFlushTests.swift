import Testing
@testable import CupoUI

@MainActor
@Suite("Quit waits for the model’s saves, for at most a short budget")
struct QuitFlushTests {
    @Test("The reply is sent once the saves have finished")
    func replyAfterTheWork() async {
        var saved = false
        await withCheckedContinuation { (replied: CheckedContinuation<Void, Never>) in
            QuitFlush.run(work: { saved = true }, budget: .seconds(30), reply: { replied.resume() })
        }
        #expect(saved)
    }

    @Test("The reply is sent when the budget has passed, and the saves go on in the background")
    func replyAtTheBudget() async {
        var saved = false
        await withCheckedContinuation { (replied: CheckedContinuation<Void, Never>) in
            QuitFlush.run(
                work: {
                    try? await Task.sleep(for: .seconds(30))
                    saved = true
                },
                budget: .milliseconds(1),
                reply: { replied.resume() }
            )
        }
        #expect(saved == false)
    }

    @Test("The gate calls its reply once, however many paths reach it")
    func replyOnce() {
        var calls = 0
        let gate = ReplyGate(reply: { calls += 1 })
        gate.fire()
        gate.fire()
        #expect(calls == 1)
    }
}
