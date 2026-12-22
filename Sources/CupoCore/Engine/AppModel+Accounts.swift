import Foundation

extension AppModel {
    // MARK: Creating

    /// A new, unsaved account of `kind`. It joins `accounts` only when passed to `addAccount`.
    public func makeDraftAccount(kind: ProviderKind) -> AgentAccount {
        AccountFactory.makeAccount(kind: kind, existing: accounts, now: now)
    }

    /// Adds the account at the end of the list and saves it. An id that is already present is ignored. Once the saved state
    /// is loaded, an enabled account shows data at once: its first refresh starts in the background, as the scheduler starts
    /// one. Before that nothing is read, because loading replaces the accounts.
    public func addAccount(_ account: AgentAccount) {
        guard !accounts.contains(where: { $0.id == account.id }) else { return }
        var added = account
        added.sortIndex = AccountFactory.nextSortIndex(accounts)
        replaceAccounts(AccountFactory.normalized(accounts + [added]))
        persistAccounts()
        if added.isEnabled, hasLoaded {
            scheduleEditRefresh(for: added.id)
        }
    }

    /// Adds a copy directly after the original and returns it, or `nil` when the id is unknown. Once the saved state is
    /// loaded, an enabled copy is refreshed at once, like an added account.
    @discardableResult
    public func duplicateAccount(id: UUID) -> AgentAccount? {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return nil }
        let copy = AccountFactory.duplicate(accounts[index], existing: accounts, now: now)
        var list = accounts
        list.insert(copy, at: index + 1)
        replaceAccounts(renumbered(list))
        persistAccounts()
        if copy.isEnabled, hasLoaded {
            scheduleEditRefresh(for: copy.id)
        }
        return accounts[index + 1]
    }

    // MARK: Editing

    /// Replaces the stored record with the same id and keeps its position. The stored `sortIndex` wins over the
    /// one passed in, so an editor working on an older copy cannot undo a reorder. An unknown id is ignored, so a
    /// deleted account is never recreated.
    ///
    /// A change to the provider, the settings, the manual windows or the enabled flag starts a refresh at once.
    public func updateAccount(_ account: AgentAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        let previous = accounts[index]
        var updated = account
        updated.sortIndex = previous.sortIndex
        var list = accounts
        list[index] = updated
        replaceAccounts(list)
        persistAccounts()
        if affectsReading(previous, updated) {
            // A reading and the history samples describe the provider and configuration that produced them. A failed
            // refresh of an edited account must not keep showing the numbers of the old provider or the old windows.
            let changesData = previous.provider != updated.provider
                || previous.settings != updated.settings
                || previous.manualWindows != updated.manualWindows
            if changesData {
                var remaining = snapshots
                remaining[account.id] = nil
                replaceSnapshots(remaining)
                persistSnapshots()
                deleteStoredHistory(for: account.id)
            }
            if changesData || !updated.isEnabled {
                tokenFigureEpoch[account.id, default: 0] += 1
                pendingTokenFigures[account.id] = nil
                catchUpCounts.removeValue(forKey: account.id)?.cancel()
                catchUpEpoch[account.id] = nil
            }
            configRevisions[account.id, default: 0] += 1
            consecutiveFailures[account.id] = 0
            lastErrors[account.id] = nil
            backoffRandomUnit[account.id] = nil
            circuitBreakers[account.id] = nil
            lastAttemptAt[account.id] = nil
            if updated.isEnabled {
                scheduleEditRefresh(for: account.id)
            }
        }
    }

    /// Enables or disables an account and saves it. Enabling refreshes it at once.
    public func setEnabled(_ isEnabled: Bool, id: UUID) {
        guard let index = accounts.firstIndex(where: { $0.id == id }),
              accounts[index].isEnabled != isEnabled else { return }
        var list = accounts
        list[index].isEnabled = isEnabled
        replaceAccounts(list)
        persistAccounts()
        configRevisions[id, default: 0] += 1
        if !isEnabled {
            tokenFigureEpoch[id, default: 0] += 1
            pendingTokenFigures[id] = nil
            catchUpCounts.removeValue(forKey: id)?.cancel()
            catchUpEpoch[id] = nil
        }
        if isEnabled {
            scheduleEditRefresh(for: id)
        }
    }

    /// Moves accounts the way a SwiftUI list does, renumbers `sortIndex` and saves. A move that changes nothing
    /// is not saved.
    public func moveAccounts(fromOffsets: IndexSet, toOffset: Int) {
        var list = accounts
        list.cupoMove(fromOffsets: fromOffsets, toOffset: toOffset)
        let moved = renumbered(list)
        guard moved != accounts else { return }
        replaceAccounts(moved)
        persistAccounts()
    }

    /// Puts the agents in ascending name order, comparing the names as the user’s language does, and saves the new order.
    /// Agents with the same name keep their relative order. Readings, settings and the menu bar pin are kept.
    public func sortAccountsByName() {
        let sorted = accounts.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order == .orderedSame { return lhs.createdAt < rhs.createdAt }
            return order == .orderedAscending
        }
        let reordered = renumbered(sorted)
        guard reordered != accounts else { return }
        replaceAccounts(reordered)
        persistAccounts()
    }

    // MARK: Deleting

    /// Deletes accounts together with their snapshots, history, pending refreshes and bookkeeping, and clears the
    /// menu bar pin when it pointed at a deleted account. A refresh still running for a deleted account writes
    /// nothing when it finishes.
    public func deleteAccounts(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        replaceAccounts(AccountFactory.normalized(accounts.filter { !ids.contains($0.id) }))
        persistAccounts()

        var remaining = snapshots
        for id in ids {
            remaining[id] = nil
            forgetAccount(id)
        }
        replaceSnapshots(remaining)
        persistSnapshots()

        if let pinned = settings.menuBarAccountID, ids.contains(pinned) {
            settings.menuBarAccountID = nil
        }
    }

    // MARK: Helpers

    /// Clears every piece of per-account bookkeeping and stored history for a deleted account.
    private func forgetAccount(_ id: UUID) {
        lastAttemptAt[id] = nil
        consecutiveFailures[id] = nil
        lastErrors[id] = nil
        backoffRandomUnit[id] = nil
        circuitBreakers[id] = nil
        configRevisions[id] = nil
        attemptTokens[id] = nil
        pendingTokenFigures[id] = nil
        setRefreshing(id, false)
        editRefreshTasks.removeValue(forKey: id)?.cancel()
        catchUpCounts.removeValue(forKey: id)?.cancel()
        catchUpEpoch[id] = nil
        tokenFigureEpoch[id] = nil
        deleteStoredHistory(for: id)
    }

    /// Whether an edit changes what a refresh reads or whether the account is refreshed at all.
    private func affectsReading(_ old: AgentAccount, _ new: AgentAccount) -> Bool {
        old.provider != new.provider
            || old.settings != new.settings
            || old.manualWindows != new.manualWindows
            || old.isEnabled != new.isEnabled
    }

    /// Starts the background refresh that a new, copied or changed account needs, so that it shows data without waiting for
    /// the next pass. It is the scheduler’s own kind of refresh: not user-initiated, so the Refresh spacing does not apply, and
    /// it waits for a read slot like any other. A refresh already running is not restarted. Its outcome is discarded when the
    /// configuration changed meanwhile, and the next pass retries.
    func scheduleEditRefresh(for id: UUID) {
        editRefreshTasks[id] = Task { [weak self] in
            await self?.refresh(id: id, userInitiated: false)
        }
    }

    /// The accounts with `sortIndex` set to each position. The order of `list` is kept.
    private func renumbered(_ list: [AgentAccount]) -> [AgentAccount] {
        list.enumerated().map { entry in
            var numbered = entry.element
            numbered.sortIndex = entry.offset
            return numbered
        }
    }
}
