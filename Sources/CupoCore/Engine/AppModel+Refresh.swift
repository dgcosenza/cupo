import Foundation
import os

extension AppModel {
    /// The most provider reads in flight at once, across every kind of refresh: a pass, the scheduler, a wake and the
    /// Refresh commands all share these read slots.
    static let maximumConcurrentRefreshes = 3

    private static let refreshSignposter = OSSignposter(subsystem: "net.fnxlabs.cupo", category: "refresh")
    private static let providerSignposter = OSSignposter(subsystem: "net.fnxlabs.cupo", category: "provider")

    // MARK: Scheduling

    /// One scheduling pass that waits for the refreshes it runs: refreshes every enabled account whose next refresh
    /// is due now, at most `maximumConcurrentRefreshes` at a time.
    public func tick() async {
        guard !isDataFolderInUse, !isTerminating else { return }
        await runRefreshes(dueAccountIDs(), userInitiated: false)
    }

    /// Starts a background refresh for every account that is due, and returns without waiting for them, so one slow provider
    /// never holds up the other accounts. Accounts already refreshing are skipped. Every due account starts at once: the read
    /// slots, not this loop, keep at most `maximumConcurrentRefreshes` provider reads in flight, and the rest wait for a slot.
    /// The scheduler calls this on every pass, so after launch or wake no due account waits a whole pass to start.
    func startDueRefreshes() {
        guard !isDataFolderInUse, !isTerminating else { return }
        for id in dueAccountIDs() {
            guard !refreshingAccountIDs.contains(id), backgroundRefreshes[id] == nil else { continue }
            backgroundRefreshes[id] = Task { [weak self] in
                await self?.refresh(id: id, userInitiated: false)
                self?.backgroundRefreshes[id] = nil
            }
        }
    }

    /// Refreshes every account. A disabled account is included only when `userInitiated` is `true`.
    public func refreshAll(userInitiated: Bool = true) async {
        await runRefreshes(accounts.map(\.id), userInitiated: userInitiated)
    }

    /// When the account’s next automatic refresh is due, or `nil` for an unknown or disabled account.
    public func nextRefreshDate(for id: UUID) -> Date? {
        guard let target = account(id: id), target.isEnabled else { return nil }
        return scheduledRefresh(for: id, at: now)
    }

    /// The enabled accounts whose next automatic refresh is due at the current time.
    private func dueAccountIDs() -> [UUID] {
        let time = now
        return accounts
            .filter { $0.isEnabled && scheduledRefresh(for: $0.id, at: time) <= time }
            .map(\.id)
    }

    /// The scheduling instant of an account at `time`, from its attempt history and its latest windows.
    ///
    /// The windows describe the account as of its last attempt, so their reset times are judged against that
    /// instant. A reset that passed after the attempt must still pull the next refresh forward, and judging it
    /// against `time` would drop it. An attempt that lies ahead of the clock means the clock was set back: the
    /// account is due now, and the schedule restarts from the corrected clock rather than waiting out the difference.
    func scheduledRefresh(for id: UUID, at time: Date) -> Date {
        if let last = lastAttemptAt[id], last > time {
            return time
        }
        let interval: TimeInterval
        if account(id: id)?.provider == .claudeCode {
            interval = max(settings.effectiveRefreshInterval, 900)
        } else {
            interval = settings.effectiveRefreshInterval
        }
        return RefreshPolicy.nextRefreshDate(
            lastAttempt: lastAttemptAt[id],
            interval: interval,
            consecutiveFailures: consecutiveFailures[id, default: 0],
            lastError: lastErrors[id],
            windows: snapshots[id]?.windows ?? [],
            now: lastAttemptAt[id] ?? time,
            randomUnit: backoffRandomUnit[id] ?? 1
        )
    }

    /// Runs one refresh per id, with at most `maximumConcurrentRefreshes` in flight, and returns when all have finished.
    private func runRefreshes(_ ids: [UUID], userInitiated: Bool) async {
        guard !ids.isEmpty else { return }
        let signpostID = Self.refreshSignposter.makeSignpostID()
        let state = Self.refreshSignposter.beginInterval("refresh.pass", id: signpostID)
        defer { Self.refreshSignposter.endInterval("refresh.pass", state) }
        await withTaskGroup(of: Void.self) { group in
            var pending = ids.makeIterator()
            for _ in 0..<Swift.min(Self.maximumConcurrentRefreshes, ids.count) {
                guard let id = pending.next() else { break }
                group.addTask { await self.refresh(id: id, userInitiated: userInitiated) }
            }
            for await _ in group {
                guard let id = pending.next() else { continue }
                group.addTask { await self.refresh(id: id, userInitiated: userInitiated) }
            }
        }
    }

    // MARK: Refreshing

    /// Refreshes one account and folds the outcome into its snapshot.
    ///
    /// Does nothing when the account is unknown, disabled (unless `userInitiated`), already refreshing, or
    /// attempted less than `userInitiatedSpacing` ago (user refreshes only). The provider’s error becomes the
    /// snapshot status, and the windows of the last success are kept. The read waits for a free read slot, and
    /// the provider has `fetchDeadline` to answer once it has one. A successful reading gets its token figures
    /// first, within `tokenCountingDeadline`.
    public func refresh(id: UUID, userInitiated: Bool = true) async {
        guard !isDataFolderInUse, !isTerminating, let target = account(id: id), target.isEnabled || userInitiated else { return }
        guard !refreshingAccountIDs.contains(id) else { return }
        let startedAt = now
        if userInitiated, let last = lastAttemptAt[id] {
            // A negative interval means the clock was set back. It must not silence the Refresh button.
            let elapsed = startedAt.timeIntervalSince(last)
            if elapsed >= 0, elapsed < RefreshPolicy.userInitiatedSpacing {
                return
            }
        }

        var breaker = circuitBreakers[id] ?? CircuitBreaker()
        breaker.beginProbeIfDue(at: startedAt)
        if !breaker.allowsRead(at: startedAt), let until = breaker.opensUntil {
            guard userInitiated else {
                circuitBreakers[id] = breaker
                applyCircuitOpenStatus(for: id, until: until)
                return
            }
            breaker = CircuitBreaker(state: .halfOpen)
        }
        circuitBreakers[id] = breaker

        let token = UUID()
        let revision = configRevisions[id, default: 0]
        let previousAttempt = lastAttemptAt[id]
        attemptTokens[id] = token
        setRefreshing(id, true)
        lastAttemptAt[id] = startedAt

        CupoLog.refresh.event(.debug, "refresh.start", provider: target.provider)

        let outcome: Result<ProviderReading, ProviderError>
        do {
            let reading = try await readUnderSlot(for: target)
            outcome = .success(await withTokenFigures(reading, for: target))
        } catch is CancellationError {
            // A cancelled attempt says nothing about the account: it records no outcome, and it must not push
            // the next refresh back either, so the previous attempt time is restored.
            if attemptTokens[id] == token {
                lastAttemptAt[id] = previousAttempt
            }
            finishAttempt(id: id, token: token)
            return
        } catch let error as ProviderError {
            outcome = .failure(error)
        } catch {
            outcome = .failure(.invalidResponse(String(localized: "Unexpected error.")))
        }

        let elapsedMs = max(0, (self.now.timeIntervalSince(startedAt) * 1000).rounded())
        let durationMs = elapsedMs.isFinite ? (Int(exactly: min(elapsedMs, Double(Int.max / 2))) ?? 0) : 0
        switch outcome {
        case .success:
            CupoLog.refresh.event(.debug, "refresh.finish", provider: target.provider, durationMs: durationMs)
        case .failure(let error):
            CupoLog.refresh.event(.error, "refresh.finish", provider: target.provider, errorCase: error.caseName, durationMs: durationMs)
        }

        completeAttempt(id: id, token: token, revision: revision, outcome: outcome)
    }

    /// One provider read of a refresh, taking one of the slots that every refresh shares. A refresh that finds all
    /// slots taken waits in a first-in, first-out line, and the read that frees a slot hands it to the refresh that
    /// has waited longest, so the scheduler, a wake pass, Refresh All and the Refresh commands never run more than
    /// `maximumConcurrentRefreshes` reads together. An account deleted while it waited is not read at all.
    func readUnderSlot(for target: AgentAccount) async throws -> ProviderReading {
        try await readSlots.acquire()
        defer { readSlots.release() }
        guard account(id: target.id) != nil else {
            throw CancellationError()
        }
        return try await fetchWithDeadline(for: target)
    }

    /// Reads the account once without changing any state. Used by the editor’s connection check. A check whose
    /// task was cancelled is reported as a network failure, not as an unexpected error. A copy whose data folder
    /// another copy holds does not read at all, because a second reader can renew a rotating sign-in the first holds.
    public func testConnection(for account: AgentAccount) async -> Result<ProviderReading, ProviderError> {
        guard !isDataFolderInUse else {
            return .failure(.unavailable(Self.dataFolderInUseMessage))
        }
        do {
            // A check is a provider read like any other. Sharing the slots keeps a check from running beside the maximum
            // number of refreshes, which matters for the agents whose readers renew a rotating sign-in.
            try await readSlots.acquire()
            defer { readSlots.release() }
            return .success(try await fetchWithDeadline(for: account))
        } catch let error as ProviderError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.network(String(localized: "The check was cancelled.")))
        } catch {
            return .failure(.invalidResponse(String(localized: "Unexpected error.")))
        }
    }

    /// The provider’s reading for the account. Throws only `ProviderError`, or `CancellationError` when the
    /// surrounding task was cancelled.
    func fetchUsage(for account: AgentAccount) async throws -> ProviderReading {
        guard let provider = registry.provider(for: account.provider) else {
            throw ProviderError.unavailable(String(localized: "Cupo has no reader for this type of agent."))
        }
        do {
            return try await provider.fetchUsage(for: account, in: environment)
        } catch let error as ProviderError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ProviderError.invalidResponse(String(localized: "Unexpected error."))
        }
    }

    /// The reading of `fetchUsage`, but abandoned once `fetchDeadline` passes. A provider that never answers cannot
    /// hold the account, and with it the schedule: the abandoned call is cancelled, and whatever it answers later is
    /// ignored because the attempt has already ended. Cancelling the caller cancels the call too.
    func fetchWithDeadline(for account: AgentAccount) async throws -> ProviderReading {
        let signpostID = Self.providerSignposter.makeSignpostID()
        let state = Self.providerSignposter.beginInterval("provider.read", id: signpostID)
        defer { Self.providerSignposter.endInterval("provider.read", state) }
        let outcome = CompletionGate<Result<ProviderReading, Error>>()
        let fetch = Task {
            do {
                outcome.resolve(.success(try await self.fetchUsage(for: account)))
            } catch {
                outcome.resolve(.failure(error))
            }
        }
        let deadline = Task {
            do {
                try await Task.sleep(for: self.fetchDeadline)
            } catch {
                return
            }
            outcome.resolve(.failure(ProviderError.network(String(localized: "The provider did not answer in time."))))
        }
        let result = await withTaskCancellationHandler {
            await outcome.wait()
        } onCancel: {
            fetch.cancel()
            outcome.resolve(.failure(CancellationError()))
        }
        fetch.cancel()
        deadline.cancel()
        return try result.get()
    }

    /// Stores a finished attempt. Nothing is written for an attempt whose account was deleted while the provider
    /// was working, even when an account with the same id was added again since. A configuration edited meanwhile
    /// makes the outcome obsolete, so the next pass retries.
    func completeAttempt(id: UUID, token: UUID, revision: Int, outcome: Result<ProviderReading, ProviderError>) {
        defer { finishAttempt(id: id, token: token) }
        // A quit has already saved the final state. An answer that arrives after it must not write a snapshot or history.
        guard !isTerminating, attemptTokens[id] == token, let current = account(id: id) else { return }
        guard configRevisions[id, default: 0] == revision else {
            lastAttemptAt[id] = nil
            return
        }

        let previous = snapshots[id]
        let time = now
        var snapshot = SnapshotReducer.reduce(previous: previous, accountID: id, outcome: outcome, now: time)
        // A count that finished while this refresh was in flight has its figures waiting for this snapshot (E4.2).
        if let pending = pendingTokenFigures.removeValue(forKey: id),
           let figured = TokenFigures.applying(pending.targets, pending.tallies, to: snapshot) {
            snapshot = figured
        }
        setSnapshot(snapshot)
        persistSnapshots()

        switch outcome {
        case .success(let reading):
            consecutiveFailures[id] = 0
            lastErrors[id] = nil
            backoffRandomUnit[id] = nil
            circuitBreakers[id, default: CircuitBreaker()].recordSuccess()
            let sampleTime = Self.historyTimestamp(for: reading, fetchedAt: time)
            recordHistory(for: id, windows: reading.windows, at: sampleTime)
            planNotifications(account: current, previous: previous, current: snapshot, at: time)
        case .failure(let error):
            consecutiveFailures[id, default: 0] += 1
            lastErrors[id] = error
            if backoffRandomUnit[id] == nil {
                backoffRandomUnit[id] = environment.randomUnit()
            }
            let retryAt = scheduledRefresh(for: id, at: time)
            var breaker = circuitBreakers[id, default: CircuitBreaker()]
            let previousState = breaker.state
            breaker.recordFailure(consecutiveFailures: consecutiveFailures[id, default: 0], retryAt: retryAt)
            circuitBreakers[id] = breaker
            if case .open = breaker.state, case .failed = snapshot.status {
                let shouldSurface = previousState == .halfOpen
                    || (previousState == .closed && consecutiveFailures[id, default: 0] >= CircuitBreaker.failureThreshold)
                if shouldSurface {
                    let message = Self.nextAttemptMessage(until: retryAt)
                    if snapshot.status.message != message {
                        snapshot.status = .failed(message)
                        setSnapshot(snapshot)
                        persistSnapshots()
                    }
                }
            }
        }
    }

    /// Clears the in-flight mark, but only for the attempt that set it.
    func finishAttempt(id: UUID, token: UUID) {
        guard attemptTokens[id] == token else { return }
        attemptTokens[id] = nil
        pendingTokenFigures[id] = nil
        setRefreshing(id, false)
    }

    /// The instant a successful reading’s history samples are stamped with: `reading.dataAsOf` when the provider
    /// supplies a finite past observation time (such as a local cache’s read time), clamped to `fetchedAt`, otherwise
    /// `fetchedAt`. Prevents unchanged cached values from being stamped onto `now` and distorting charts or forecasts.
    static func historyTimestamp(for reading: ProviderReading, fetchedAt: Date) -> Date {
        guard let dataAsOf = reading.dataAsOf,
              dataAsOf.timeIntervalSince1970.isFinite,
              dataAsOf.timeIntervalSince1970 > 0 else {
            return fetchedAt
        }
        return min(dataAsOf, fetchedAt)
    }

    /// Samples the windows of a successful reading that need a new history point.
    private func recordHistory(for id: UUID, windows: [QuotaWindow], at time: Date) {
        let existing = cachedHistory(for: id)
        let points = HistoryRecorder.pointsToRecord(previous: existing, windows: windows, now: time)
        appendHistory(points, for: id)
        // Reading the history may have left out saved samples; say so outside any view update.
        reportLoadNotices()
    }

    /// Plans the notifications of one refresh, records them in the ledger and hands them to the handler. The history
    /// lets the planner forecast the pace of each window, so it is read here, after the new sample was recorded.
    private func planNotifications(account: AgentAccount, previous: UsageSnapshot?, current: UsageSnapshot,
                                   at time: Date) {
        let events = NotificationPlanner.events(account: account, previous: previous, current: current,
                                                settings: settings, ledger: ledger, now: time,
                                                history: cachedHistory(for: account.id))
        guard !events.isEmpty else { return }
        ledger = NotificationPlanner.recording(events, in: ledger, now: time)
        persistLedger()
        notificationHandler?(events)
    }

    /// Marks an account as circuit-open without consuming a read slot or counting a new failure.
    private func applyCircuitOpenStatus(for id: UUID, until: Date) {
        let message = Self.nextAttemptMessage(until: until)
        var snapshot = snapshots[id] ?? UsageSnapshot(accountID: id, fetchedAt: now, status: .failed(message), source: .liveAPI)
        snapshot.accountID = id
        snapshot.fetchedAt = now
        snapshot.status = .failed(message)
        setSnapshot(snapshot)
        persistSnapshots()
    }

    /// User-facing status message for a deferred retry.
    static func nextAttemptMessage(until: Date) -> String {
        let time = until.formatted(date: .omitted, time: .shortened)
        return String(localized: "Could not update. Next attempt at \(time).")
    }
}
