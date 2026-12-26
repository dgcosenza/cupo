import Foundation

extension AppModel {
    // MARK: Saving

    /// Saves the accounts, unless this run could not read them: replacing an unread file would lose it.
    func persistAccounts() {
        guard !isDataFolderInUse else { return }
        guard !unreadableFiles.contains(.accounts) else {
            reportStorageError(String(localized: "Cupo could not read your saved agents, so changes to them are not saved until Cupo restarts."), for: .accounts)
            return
        }
        do {
            try storage.saveAccounts(accounts)
            clearStorageError(for: .accounts)
        } catch {
            reportStorageError(Self.saveFailure(error, fallback: String(localized: "Cupo could not save your agents. Recent changes may be lost when Cupo quits.")),
                               for: .accounts)
        }
    }

    /// Saves the snapshots exactly as they are held in memory. They are a cache, so replacing them is safe.
    func persistSnapshots() {
        guard !isDataFolderInUse else { return }
        do {
            try storage.saveSnapshots(snapshots)
            clearStorageError(for: .snapshots)
        } catch {
            reportStorageError(Self.saveFailure(error, fallback: String(localized: "Cupo could not save the latest usage numbers.")),
                               for: .snapshots)
        }
    }

    /// Saves the settings, unless this run could not read them.
    func persistSettings() {
        guard !isDataFolderInUse else { return }
        guard !unreadableFiles.contains(.settings) else {
            reportStorageError(String(localized: "Cupo could not read your saved settings, so changes are not saved until Cupo restarts."), for: .settings)
            return
        }
        do {
            try storage.saveSettings(settings)
            clearStorageError(for: .settings)
        } catch {
            reportStorageError(Self.saveFailure(error, fallback: String(localized: "Cupo could not save your settings.")), for: .settings)
        }
    }

    /// Saves the notification ledger, unless this run could not read it.
    func persistLedger() {
        guard !isDataFolderInUse else { return }
        guard !unreadableFiles.contains(.ledger) else {
            reportStorageError(String(localized: "Cupo could not read its notification history, so it is not saved until Cupo restarts."), for: .ledger)
            return
        }
        do {
            try storage.saveNotificationLedger(ledger)
            clearStorageError(for: .ledger)
        } catch {
            reportStorageError(Self.saveFailure(error, fallback: String(localized: "Cupo could not save its notification history.")), for: .ledger)
        }
    }

    /// The sentence shown for a failed save: the storage’s own sentence when it has one, otherwise the fallback.
    private static func saveFailure(_ error: Error, fallback: String) -> String {
        (error as? LocalizedError)?.errorDescription ?? fallback
    }

    // MARK: Usage history

    /// The stored history of one account, read on first use and kept in memory for the session.
    func cachedHistory(for id: UUID) -> [HistoryPoint] {
        if let cached = historyCache[id] {
            return cached
        }
        do {
            let points = try storage.loadHistory(accountID: id)
            historyCache[id] = points
            historyByWindowCache[id] = nil
            // A history file can be compacted lazily, so its own load notices may arrive after the initial load.
            reportLoadNotices()
            return points
        } catch {
            // Samples are kept in memory only for this session, so the unread file is never overwritten.
            unreadableHistory.insert(id)
            historyCache[id] = []
            historyByWindowCache[id] = nil
            reportStorageError(String(localized: "Cupo could not read the usage history of an agent. New history is kept for this session only."), for: .history(id))
            reportLoadNotices()
            return []
        }
    }

    /// Cached per-window sorted history arrays for `id`, built once from `cachedHistory(for:)` until invalidated.
    func cachedHistoryByWindow(for id: UUID) -> [String: [HistoryPoint]] {
        if let indexed = historyByWindowCache[id] {
            return indexed
        }
        let points = cachedHistory(for: id)
        var grouped: [String: [HistoryPoint]] = [:]
        for point in points {
            grouped[point.windowID, default: []].append(point)
        }
        for key in grouped.keys {
            grouped[key]?.sort { $0.timestamp < $1.timestamp }
        }
        historyByWindowCache[id] = grouped
        return grouped
    }

    /// Appends new samples to the in-memory history, then to storage. The in-memory copy follows the same retention
    /// and cap rules as storage, whether or not the write succeeds, so memory cannot grow past the cap while storage refuses.
    /// Samples that a failed write did not save are retried with the next append.
    func appendHistory(_ points: [HistoryPoint], for id: UUID) {
        guard !points.isEmpty else { return }
        let current = cachedHistory(for: id)
        historyCache[id] = HistoryMerge.merged(
            stored: current,
            appending: points,
            now: now,
            retention: FileAppStorage.historyRetention,
            cap: FileAppStorage.maxHistoryPointsPerAccount
        )
        historyByWindowCache[id] = nil
        pendingHistoryAppends[id] = HistoryMerge.merged(
            stored: pendingHistoryAppends[id] ?? [],
            appending: points,
            now: now,
            retention: FileAppStorage.historyRetention,
            cap: FileAppStorage.maxHistoryPointsPerAccount
        )
        guard !isDataFolderInUse, !unreadableHistory.contains(id) else { return }
        do {
            try storage.appendHistory(pendingHistoryAppends[id] ?? [], accountID: id)
            pendingHistoryAppends[id] = nil
            clearStorageError(for: .history(id))
        } catch {
            reportStorageError(Self.saveFailure(error, fallback: String(localized: "Cupo could not save the usage history.")),
                               for: .history(id))
        }
    }

    /// Removes the stored and in-memory history of one account.
    func deleteStoredHistory(for id: UUID) {
        historyCache[id] = nil
        historyByWindowCache[id] = nil
        pendingHistoryAppends[id] = nil
        unreadableHistory.remove(id)
        guard !isDataFolderInUse else { return }
        do {
            try storage.deleteHistory(accountID: id)
            clearStorageError(for: .history(id))
        } catch {
            reportStorageError(Self.saveFailure(error, fallback: String(localized: "Cupo could not delete the usage history.")),
                               for: .history(id))
        }
    }

    /// Deletes the usage history of every agent. Snapshots, accounts and settings are untouched.
    public func clearHistory() {
        for account in accounts {
            deleteStoredHistory(for: account.id)
        }
    }
}
