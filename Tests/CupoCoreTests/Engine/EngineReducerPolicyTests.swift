import Foundation
import Testing
@testable import CupoCore

@Suite struct EngineSnapshotReducerTests {
    let id = EngineFixtures.codexID
    let now = EngineFixtures.start.addingTimeInterval(100)

    @Test func successReplacesWindowsAndStampsTheAttempt() {
        let resetAt = now.addingTimeInterval(3600)
        let windows = [EngineFixtures.window(used: 0.42, resetsAt: resetAt)]
        let dataDate = now.addingTimeInterval(-3 * 3600)
        let facts = [UsageFact(label: "Reset credits", value: "2 available")]
        let reading = EngineFixtures.reading(windows, plan: "Pro", label: "tester@example.com",
                                             source: .localCache, dataAsOf: dataDate, facts: facts)
        let snapshot = SnapshotReducer.reduce(previous: nil, accountID: id, outcome: .success(reading), now: now)
        #expect(snapshot.accountID == id)
        #expect(snapshot.status == .ok)
        #expect(snapshot.fetchedAt == now)
        #expect(snapshot.lastSuccessAt == now)
        #expect(snapshot.dataAsOf == dataDate)
        #expect(snapshot.source == .localCache)
        #expect(snapshot.windows == windows)
        #expect(snapshot.facts == facts)
        #expect(snapshot.planName == "Pro")
        #expect(snapshot.accountLabel == "tester@example.com")
    }

    @Test func successKeepsPreviousPlanAndLabelWhenTheReadingHasNone() {
        let previous = UsageSnapshot(accountID: id, fetchedAt: now, lastSuccessAt: now, status: .ok,
                                     source: .liveAPI, planName: "Plus", accountLabel: "old@example.com")
        let reading = EngineFixtures.reading([], plan: "   ", label: nil)
        let later = now.addingTimeInterval(60)
        let snapshot = SnapshotReducer.reduce(previous: previous, accountID: id, outcome: .success(reading), now: later)
        #expect(snapshot.planName == "Plus")
        #expect(snapshot.accountLabel == "old@example.com")
        #expect(snapshot.lastSuccessAt == later)
    }

    @Test func successReplacesPlanAndLabelWhenTheReadingHasThem() {
        let previous = UsageSnapshot(accountID: id, fetchedAt: now, status: .ok, source: .liveAPI,
                                     planName: "Plus", accountLabel: "old@example.com")
        let reading = EngineFixtures.reading([], plan: "Max", label: "new@example.com")
        let snapshot = SnapshotReducer.reduce(previous: previous, accountID: id, outcome: .success(reading), now: now)
        #expect(snapshot.planName == "Max")
        #expect(snapshot.accountLabel == "new@example.com")
    }

    @Test func failureKeepsEverythingButTheStatusAndTheAttemptTime() {
        let windows = [EngineFixtures.window(used: 0.61, resetsAt: now.addingTimeInterval(7200))]
        let lastSuccess = now.addingTimeInterval(-600)
        let dataDate = lastSuccess.addingTimeInterval(-30)
        let facts = [UsageFact(label: "Plan", value: "Plus")]
        let previous = UsageSnapshot(accountID: id, fetchedAt: lastSuccess, lastSuccessAt: lastSuccess,
                                     dataAsOf: dataDate, status: .ok, source: .cliBridge, planName: "Plus",
                                     accountLabel: "tester@example.com", windows: windows, facts: facts)
        let later = now.addingTimeInterval(120)
        let snapshot = SnapshotReducer.reduce(previous: previous, accountID: id,
                                              outcome: .failure(.network("The request timed out.")), now: later)
        #expect(snapshot.status == .failed("The request timed out."))
        #expect(snapshot.fetchedAt == later)
        #expect(snapshot.lastSuccessAt == lastSuccess)
        #expect(snapshot.dataAsOf == dataDate)
        #expect(snapshot.windows == windows)
        #expect(snapshot.facts == facts)
        #expect(snapshot.source == .cliBridge)
        #expect(snapshot.planName == "Plus")
        #expect(snapshot.accountLabel == "tester@example.com")
    }

    @Test func failureClassesMapToTheirStatuses() {
        let cases: [(ProviderError, SnapshotStatus)] = [
            (.needsAuthentication("Sign in again."), .needsAuthentication("Sign in again.")),
            (.notInstalled("Install the tool."), .unavailable("Install the tool.")),
            (.unavailable("Not on this plan."), .unavailable("Not on this plan.")),
            (.invalidResponse("The reply was unreadable."), .failed("The reply was unreadable.")),
            (.rateLimited(retryAfter: 120),
             .failed("The provider asked Cupo to wait 120 seconds before retrying.")),
            (.network("You appear to be offline."), .failed("You appear to be offline.")),
        ]
        for (error, expected) in cases {
            let snapshot = SnapshotReducer.reduce(previous: nil, accountID: id, outcome: .failure(error), now: now)
            #expect(snapshot.status == expected)
        }
    }

    @Test func failureWithoutPreviousYieldsAnEmptySnapshot() {
        let snapshot = SnapshotReducer.reduce(previous: nil, accountID: id,
                                              outcome: .failure(.needsAuthentication("Sign in.")), now: now)
        #expect(snapshot.windows.isEmpty)
        #expect(snapshot.facts.isEmpty)
        #expect(snapshot.lastSuccessAt == nil)
        #expect(snapshot.dataAsOf == nil)
        #expect(snapshot.fetchedAt == now)
        #expect(snapshot.status == .needsAuthentication("Sign in."))
    }
}

@Suite struct EngineRefreshPolicyTests {
    let t0 = EngineFixtures.start

    @Test func backoffFollowsTheSchedule() {
        #expect(RefreshPolicy.backoff(consecutiveFailures: 1, randomUnit: 1) == 60)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 2, randomUnit: 1) == 120)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 3, randomUnit: 1) == 240)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 4, randomUnit: 1) == 480)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 5, randomUnit: 1) == 960)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 6, randomUnit: 1) == 1800)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 50, randomUnit: 1) == 1800)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 0, randomUnit: 1) == 60)
    }

    @Test func backoffUsesFullJitterAndIsDeterministic() {
        #expect(RefreshPolicy.backoff(consecutiveFailures: 3, randomUnit: 0) == 0)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 3, randomUnit: 0.5) == 120)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 6, randomUnit: 0.25) == 450)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 2, randomUnit: 2) == 120)
        #expect(RefreshPolicy.backoff(consecutiveFailures: 2, randomUnit: -1) == 0)
    }

    @Test func withoutAnAttemptTheRefreshIsDueNow() {
        let next = RefreshPolicy.nextRefreshDate(lastAttempt: nil, interval: 300, consecutiveFailures: 0,
                                                 lastError: nil, windows: [], now: t0)
        #expect(next == t0)
    }

    @Test func aSuccessWaitsOneInterval() {
        let next = RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 300, consecutiveFailures: 0,
                                                 lastError: nil, windows: [], now: t0.addingTimeInterval(10))
        #expect(next == t0.addingTimeInterval(300))
    }

    @Test func transientFailuresBackOff() {
        let first = RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 300, consecutiveFailures: 1,
                                                  lastError: .network("offline"), windows: [], now: t0, randomUnit: 1)
        #expect(first == t0.addingTimeInterval(60))
        let third = RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 300, consecutiveFailures: 3,
                                                  lastError: .network("offline"), windows: [], now: t0, randomUnit: 1)
        #expect(third == t0.addingTimeInterval(240))
    }

    @Test func rateLimitUsesTheLongerOfTheProviderHintAndTheBackOff() {
        func next(_ retryAfter: TimeInterval?, failures: Int) -> Date {
            RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 300, consecutiveFailures: failures,
                                          lastError: .rateLimited(retryAfter: retryAfter), windows: [], now: t0)
        }
        #expect(next(30, failures: 1) == t0.addingTimeInterval(60))
        #expect(next(600, failures: 1) == t0.addingTimeInterval(600))
        #expect(next(nil, failures: 1) == t0.addingTimeInterval(120))
        #expect(next(Double.infinity, failures: 1) == t0.addingTimeInterval(120))
        #expect(next(-5, failures: 1) == t0.addingTimeInterval(60))
        #expect(next(30, failures: 4) == t0.addingTimeInterval(480))
    }

    @Test func blockedFailuresWaitTheLongerOfTheIntervalAndTheBlockedRetry() {
        let blocked: [ProviderError] = [
            .needsAuthentication("Sign in."), .notInstalled("Install."),
            .unavailable("Not on this plan."), .invalidResponse("Unreadable."),
        ]
        for error in blocked {
            let short = RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 300, consecutiveFailures: 5,
                                                      lastError: error, windows: [], now: t0)
            #expect(short == t0.addingTimeInterval(600))
            let long = RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 1800, consecutiveFailures: 5,
                                                     lastError: error, windows: [], now: t0)
            #expect(long == t0.addingTimeInterval(1800))
        }
    }

    @Test func aResetDoesNotOverrideTheProviderRetryAfter() {
        let now = t0.addingTimeInterval(10)
        let window = EngineFixtures.window(used: 0.5, resetsAt: t0.addingTimeInterval(300))
        let next = RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 1800, consecutiveFailures: 1,
                                                 lastError: .rateLimited(retryAfter: 3600), windows: [window], now: now)
        #expect(next == t0.addingTimeInterval(3600))
    }

    @Test func anEnabledResetInTheFuturePullsTheRefreshForward() {
        let now = t0.addingTimeInterval(10)
        let window = EngineFixtures.window(used: 0.5, resetsAt: t0.addingTimeInterval(600))
        let next = RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 1800, consecutiveFailures: 0,
                                                 lastError: nil, windows: [window], now: now)
        #expect(next == t0.addingTimeInterval(620))
    }

    @Test func disabledAndPastResetsDoNotPullTheRefreshForward() {
        let now = t0.addingTimeInterval(10)
        let disabled = EngineFixtures.window(used: 0.5, resetsAt: t0.addingTimeInterval(600), disabled: true)
        let past = EngineFixtures.window("weekly", kind: .weekly, used: 0.5, resetsAt: t0.addingTimeInterval(5))
        let next = RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 1800, consecutiveFailures: 0,
                                                 lastError: nil, windows: [disabled, past], now: now)
        #expect(next == t0.addingTimeInterval(1800))
    }

    @Test func aPulledForwardRefreshIsNeverCloserThanTheMinimumSpacing() {
        let now = t0.addingTimeInterval(10)
        let window = EngineFixtures.window(used: 0.5, resetsAt: now.addingTimeInterval(1))
        let next = RefreshPolicy.nextRefreshDate(lastAttempt: t0, interval: 1800, consecutiveFailures: 0,
                                                 lastError: nil, windows: [window], now: now)
        #expect(next == t0.addingTimeInterval(RefreshPolicy.minimumSpacing))
    }
}
