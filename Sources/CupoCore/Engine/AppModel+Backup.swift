import Foundation

extension AppModel {
    // MARK: Backup

    /// The agents and settings as a backup document, exported at `date` (the injected clock by default).
    public func makeBackup(at date: Date? = nil) throws -> Data {
        try BackupDocument.encode(accounts: accounts, settings: settings, exportedAt: date ?? now)
    }

    /// Replaces every agent and every setting with the contents of `data`. Usage readings are dropped, so no card shows a
    /// number that was never read under the restored agent; enabled agents are read again at once. Callers confirm with the
    /// user first: the current agents are not recoverable from here.
    @discardableResult
    public func restoreBackup(_ data: Data) throws -> Int {
        guard !isDataFolderInUse else { throw BackupError.restoreUnavailable }
        // Restoring writes over the agents and settings this run holds. If either could not be read, that would replace
        // data this run never saw; a restart gives the storage another chance to read it.
        guard !unreadableFiles.contains(.accounts), !unreadableFiles.contains(.settings) else {
            throw BackupError.currentDataUnreadable
        }
        let backup = try BackupDocument.decode(data)

        var restoredSettings = backup.settings
        let restoredIDs = Set(backup.accounts.map(\.id))
        if let pinned = restoredSettings.menuBarAccountID, !restoredIDs.contains(pinned) {
            restoredSettings.menuBarAccountID = nil
        }
        let restoredAccounts = AccountFactory.normalized(backup.accounts)
        let previousAccounts = accounts
        let previousSnapshots = snapshots
        let previousSettings = settings

        // Write the new state before changing the in-memory state, so a failed save leaves both the app and the files as
        // they were. This function runs synchronously on the main actor, so no refresh can interleave with the writes.
        do {
            try storage.saveAccounts(restoredAccounts)
            try storage.saveSnapshots([:])
            try storage.saveSettings(restoredSettings)
        } catch {
            // A later write may have failed after an earlier one reached the files. Put the previous state back, so the
            // error the caller shows is true: nothing was changed.
            try? storage.saveAccounts(previousAccounts)
            try? storage.saveSnapshots(previousSnapshots)
            try? storage.saveSettings(previousSettings)
            reportStorageError(String(localized: "Cupo could not save a restored backup."), for: .accounts)
            throw BackupError.restoreNotSaved
        }
        clearStorageError(for: .accounts)
        clearStorageError(for: .snapshots)
        clearStorageError(for: .settings)

        // Nothing that belongs to the current agents may finish and write over the restored state. Clearing the attempt
        // tokens makes an outcome that is already in flight find no attempt to finish.
        for task in editRefreshTasks.values { task.cancel() }
        editRefreshTasks = [:]
        for task in catchUpCounts.values { task.cancel() }
        catchUpCounts = [:]
        catchUpEpoch = [:]
        for id in tokenFigureEpoch.keys {
            tokenFigureEpoch[id, default: 0] += 1
        }
        for task in backgroundRefreshes.values { task.cancel() }
        backgroundRefreshes = [:]
        for id in refreshingAccountIDs { setRefreshing(id, false) }
        pendingTokenFigures = [:]
        lastAttemptAt = [:]
        consecutiveFailures = [:]
        lastErrors = [:]
        backoffRandomUnit = [:]
        circuitBreakers = [:]
        configRevisions = [:]
        attemptTokens = [:]

        replaceAccounts(restoredAccounts)
        // A reading belongs to the agent that produced it. A restored agent starts with no reading rather than with the
        // numbers of the agent it replaced under the same identifier.
        replaceSnapshots([:])
        isLoadingSettings = true
        settings = restoredSettings
        isLoadingSettings = false

        // History is not part of a backup. Keep it only for an agent that the backup names with the same identity and
        // reading configuration; a different provider or window list must not inherit another agent's samples.
        let restoredByID = Dictionary(uniqueKeysWithValues: restoredAccounts.map { ($0.id, $0) })
        for previous in previousAccounts {
            let keepsHistory = restoredByID[previous.id].map {
                $0.provider == previous.provider
                    && $0.settings == previous.settings
                    && $0.manualWindows == previous.manualWindows
            } ?? false
            if !keepsHistory {
                deleteStoredHistory(for: previous.id)
            }
        }

        if hasLoaded {
            for account in accounts where account.isEnabled {
                scheduleEditRefresh(for: account.id)
            }
        }
        return accounts.count
    }

    // MARK: History export

    /// The stored usage history of every agent as CSV, with the window titles of the latest reading where they are known.
    /// Histories that are not cached yet are read off the main actor, so a large history does not freeze the window.
    /// Throws when any agent’s history cannot be read instead of writing an export that silently leaves it out.
    public func usageHistoryCSV() async throws -> String {
        let accounts = self.accounts
        let cached = historyCache
        let unreadable = unreadableHistory
        let storage = self.storage
        var titles: [UUID: [String: String]] = [:]
        for account in accounts {
            if let windows = snapshots[account.id]?.windows {
                titles[account.id] = Dictionary(windows.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            }
        }

        let loaded = await Task.detached(priority: .userInitiated) {
            var points = cached
            var failed: [UUID] = []
            for account in accounts {
                if unreadable.contains(account.id) {
                    failed.append(account.id)
                    continue
                }
                guard points[account.id] == nil else { continue }
                do {
                    points[account.id] = try storage.loadHistory(accountID: account.id)
                } catch {
                    failed.append(account.id)
                }
            }
            return (points: points, failed: failed)
        }.value

        for (id, points) in loaded.points where historyCache[id] == nil {
            historyCache[id] = points
            historyByWindowCache[id] = nil
        }
        if !loaded.failed.isEmpty {
            unreadableHistory.formUnion(loaded.failed)
            reportLoadNotices()
            let names = accounts.filter { loaded.failed.contains($0.id) }.map(\.name)
            throw UsageHistoryExportError.unreadableAgents(names)
        }
        reportLoadNotices()
        return UsageHistoryExport.csv(accounts: accounts, points: loaded.points, windowTitles: titles)
    }
}
