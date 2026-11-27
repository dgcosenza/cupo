import Foundation

/// Answers refreshes for the demo accounts from `DemoCatalog`, and for hand-maintained agents from the windows they hold.
/// It reads nothing from this Mac and makes no request.
struct DemoProvider: UsageProvider {
    /// How a demo account answers a refresh.
    enum Behavior: Sendable, Equatable {
        /// Fresh windows whose resets are relative to the environment clock.
        case live
        /// A reading the app’s own cache would supply, `age` seconds behind the clock.
        case cached(age: TimeInterval)
        /// The sign-in has expired, so the agent gives no reading.
        case signedOut
        /// The agent does not answer now. The reading it gave `lastSuccessAge` seconds ago is still on the card.
        case unreachable(lastSuccessAge: TimeInterval)
    }

    let kind: ProviderKind

    func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        .found(String(localized: "Demo data. Nothing is read from this Mac."))
    }

    func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        if ProviderCatalog.descriptor(for: account.provider).isManuallyTracked {
            return try manualReading(for: account, now: environment.now())
        }
        let demo = DemoCatalog.resolve(account)
        let now = environment.now()
        switch demo.behavior {
        case .live:
            return reading(demo, now: now, source: .demo, dataAsOf: nil)
        case .cached(let age):
            return reading(demo, now: now, source: .localCache, dataAsOf: now.addingTimeInterval(-age))
        case .signedOut:
            throw ProviderError.needsAuthentication(String(localized: "Demo mode: sign in again to read this agent."))
        case .unreachable:
            throw ProviderError.network(String(localized: "Demo mode: the agent did not answer in time."))
        }
    }

    /// The reading of a hand-maintained agent, built from the windows in its record the way the live provider builds them.
    /// A window whose usage was never entered, or was entered in an earlier period, has no reading now: it reads as
    /// missing or outdated, with a zero that means "unknown" and its next reset.
    private func manualReading(for account: AgentAccount, now: Date) throws -> ProviderReading {
        guard !account.manualWindows.isEmpty else {
            throw ProviderError.unavailable(String(localized: "Add at least one window to this agent."))
        }
        let windows = account.manualWindows.map { manual -> QuotaWindow in
            // An anchor that is not a finite date has no schedule, so its window has no reset and no reading at all.
            let hasSchedule = manual.anchor.timeIntervalSinceReferenceDate.isFinite
            let reading: ReadingState = hasSchedule ? manual.reading(at: now) : .missing
            return QuotaWindow(
                id: DemoCatalog.manualWindowID(manual.id),
                kind: manual.kind,
                title: Self.displayTitle(manual.title),
                usedFraction: reading == .current ? manual.currentUsedPercent(at: now) / 100 : 0,
                resetsAt: hasSchedule ? manual.knownNextReset(after: now) : nil,
                duration: manual.periodLength(at: now),
                note: Self.note(for: reading),
                reading: reading
            )
        }
        let enteredAt = account.manualWindows.filter(\.hasEnteredUsage).map(\.usedUpdatedAt).max()
        return ProviderReading(windows: windows, source: .demo, dataAsOf: enteredAt)
    }

    /// The note that explains a hand-maintained window without a current reading. A current window carries none.
    private static func note(for reading: ReadingState) -> String? {
        switch reading {
        case .current: return nil
        case .missing: return WindowNotes.notEntered
        case .outdated: return WindowNotes.notUpdatedSinceReset
        }
    }

    /// The entered title without its surrounding white space, or "Window" when nothing else was entered.
    private static func displayTitle(_ entered: String) -> String {
        let trimmed = entered.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Window") : trimmed
    }

    private func reading(_ demo: DemoCatalog.Account, now: Date, source: SnapshotSource, dataAsOf: Date?) -> ProviderReading {
        ProviderReading(
            windows: DemoCatalog.windows(for: demo, now: now),
            planName: demo.planName,
            facts: demo.facts,
            source: source,
            dataAsOf: dataAsOf
        )
    }
}
