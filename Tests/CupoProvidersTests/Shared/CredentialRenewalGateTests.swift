import Foundation
import Testing
@testable import CupoProviders

@Suite struct CredentialRenewalGateTests {
    /// Counts the bodies that are running at once, so a test can see whether the gate serialized them.
    private actor Probe {
        private(set) var running = 0
        private(set) var peak = 0
        private(set) var total = 0

        func enter() {
            running += 1
            total += 1
            peak = max(peak, running)
        }

        func leave() {
            running -= 1
        }
    }

    @Test func renewalsOfOneCredentialNeverOverlap() async {
        let gate = CredentialRenewalGate()
        let probe = Probe()

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<6 {
                group.addTask {
                    await gate.withLock("one-sign-in") {
                        await probe.enter()
                        try? await Task.sleep(for: .milliseconds(10))
                        await probe.leave()
                    }
                }
            }
        }

        #expect(await probe.peak == 1)
        #expect(await probe.total == 6)
    }

    @Test func differentCredentialsMayRunTogether() async {
        let gate = CredentialRenewalGate()
        let probe = Probe()
        let bothRunning = AsyncStream<Void>.makeStream()

        await withTaskGroup(of: Void.self) { group in
            for key in ["first", "second"] {
                group.addTask {
                    await gate.withLock(key) {
                        await probe.enter()
                        if await probe.running == 2 {
                            bothRunning.continuation.yield()
                        }
                        try? await Task.sleep(for: .milliseconds(30))
                        await probe.leave()
                    }
                }
            }
        }
        bothRunning.continuation.finish()

        var overlaps = 0
        for await _ in bothRunning.stream {
            overlaps += 1
        }
        #expect(overlaps == 1)
        #expect(await probe.peak == 2)
    }
}
