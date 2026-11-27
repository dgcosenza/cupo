import Foundation

/// The usage history of one account in `FileAppStorage`: the line file, its migration from the earlier format, its
/// compaction and its deletion.
extension FileAppStorage {
    /// The stored usage samples of one account, oldest first. The history file is compacted on the way (see
    /// `compactHistory`). A sample that cannot be decoded is left out and reported.
    public func loadHistory(accountID: UUID) throws -> [HistoryPoint] {
        try lock.withLock {
            try compactHistory(accountID: accountID)
        }
    }

    /// Adds samples to one account’s history by appending them to its file. Samples older than the retention period are
    /// not written. An ordinary append never rewrites the file: the file is compacted when it is loaded, when an earlier-format
    /// file is migrated by the first append of a run, and whenever it has grown by more than `compactionGrowth` lines since
    /// its last compaction. An empty array changes nothing.
    public func appendHistory(_ points: [HistoryPoint], accountID: UUID) throws {
        guard !points.isEmpty else { return }
        try lock.withLock {
            try restoreMissingDocuments(except: .history)
            if historyGrowth[accountID] == nil {
                historyGrowth[accountID] = 0
                if FileManager.default.fileExists(atPath: files.legacyHistory(accountID: accountID).path) {
                    try compactHistory(accountID: accountID)
                }
            }
            let cutoff = clock().addingTimeInterval(-Self.historyRetention)
            let fresh = points.filter { $0.timestamp >= cutoff }
            guard !fresh.isEmpty else { return }
            try store.appendBytes(try HistoryLog.encode(fresh), to: files.history(accountID: accountID))
            let growth = historyGrowth[accountID, default: 0] + fresh.count
            historyGrowth[accountID] = growth
            if growth > Self.compactionGrowth {
                _ = try? compactHistory(accountID: accountID)
            }
        }
    }

    /// Removes one account’s history file, and any file of the earlier format. A missing file is not an error; an
    /// undecodable one is moved aside or kept as a copy, not deleted.
    public func deleteHistory(accountID: UUID) throws {
        try lock.withLock {
            try ensureFolderLockHeld()
            // Reading first applies the quarantine rule, so an undecodable file is moved aside instead of deleted,
            // and a file with undecodable samples keeps a copy of its bytes before it is removed.
            _ = try store.read(from: files.history(accountID: accountID), decode: HistoryLog.decode)
            _ = try store.read(from: files.legacyHistory(accountID: accountID), decode: EntryDecoders.history)
            try store.remove(files.history(accountID: accountID))
            try store.remove(files.legacyHistory(accountID: accountID))
            historyGrowth[accountID] = nil
        }
    }

    /// Reads one account’s history: the line file, and a file of the earlier format if one is left, which are merged.
    /// The result has the retention period and the cap applied and is written back to the line file, and a legacy file
    /// is removed once that write has succeeded. A read that fails throws. A write that fails is logged and the files are
    /// left as they were, so no sample is lost and the next compaction tries again.
    @discardableResult
    private func compactHistory(accountID: UUID) throws -> [HistoryPoint] {
        let url = files.history(accountID: accountID)
        let legacyURL = files.legacyHistory(accountID: accountID)
        let report = noticeFor(.usageHistory(accountID))
        let lines = try store.read(from: url, report: report, decode: HistoryLog.decode)
        let legacy = try store.read(from: legacyURL, report: report, decode: EntryDecoders.history)
        historyGrowth[accountID] = 0
        guard lines != nil || legacy != nil else { return [] }
        let kept = HistoryMerge.merged(stored: [], appending: Self.union(lines ?? [], legacy ?? []), now: clock(),
                                       retention: Self.historyRetention, cap: Self.maxHistoryPointsPerAccount)
        guard store.mayChangeFiles else { return kept }
        do {
            try restoreMissingDocuments(except: .history)
            try store.writeBytes(try HistoryLog.encode(kept), to: url)
            if legacy != nil {
                try store.remove(legacyURL)
            }
        } catch {
            Self.logger.error("Could not compact the usage history of an agent. The file was left as it was.")
        }
        return kept
    }

    /// The points of the line file and of a legacy file, without a point that both hold. A legacy file is left behind when
    /// its migration was interrupted, and its points then repeat the ones already in the line file.
    private static func union(_ lines: [HistoryPoint], _ legacy: [HistoryPoint]) -> [HistoryPoint] {
        var seen = Set(lines)
        return lines + legacy.filter { seen.insert($0).inserted }
    }
}
