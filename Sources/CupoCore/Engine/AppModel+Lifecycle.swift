import Foundation

extension AppModel {
    // MARK: Lifecycle

    /// Loads the saved state, looks for the agents that need the user’s answer and starts the scheduler.
    ///
    /// Call it before changing accounts or settings: a change made earlier is written before the saved state is read.
    /// Calling it again waits for the same load and does not start a second scheduler. After `stop()` a later call starts
    /// the scheduler again, and a `stop()` made while the load is still running cancels this call’s start. The scheduler runs
    /// only while an account is enabled (see `reconcileScheduler()`). A copy that finds the data folder held by another copy
    /// starts no scheduler.
    public func start() async {
        isSchedulingRequested = true
        if loadTask == nil {
            loadTask = Task { [weak self] in
                await self?.loadSavedState()
            }
        }
        await loadTask?.value
        reconcileScheduler()
    }

    /// Cancels the scheduler and any `start()` still waiting for its load. Refreshes that are running may be cancelled too.
    public func stop() {
        isSchedulingRequested = false
        schedulerTask?.cancel()
        schedulerTask = nil
    }

    /// Runs a scheduling pass now. Call it after the Mac wakes or the app becomes active.
    /// Coalesced: overlapping wake requests share one pass.
    public func handleWake() async {
        guard !wakeRefreshInFlight else { return }
        wakeRefreshInFlight = true
        defer { wakeRefreshInFlight = false }
        await tick()
    }

    /// Cancels in-flight refresh work before the Mac sleeps. Wake triggers a fresh coalesced pass.
    public func handleSleep() {
        for task in backgroundRefreshes.values { task.cancel() }
        for task in editRefreshTasks.values { task.cancel() }
    }

    /// Asks every registered provider whether its agent is installed and signed in on this Mac.
    public func detectAll() async -> [ProviderKind: DetectionResult] {
        var results: [ProviderKind: DetectionResult] = [:]
        for kind in registry.kinds {
            guard let provider = registry.provider(for: kind) else { continue }
            results[kind] = await provider.detect(in: environment)
        }
        return results
    }

    /// Records that the user has finished onboarding, and saves the setting. Every provider kind and template is recorded as
    /// offered too, so that none of them is asked about as new. One assignment saves the changes at once.
    public func completeOnboarding() {
        recordEverythingOffered(completingOnboarding: true)
    }

    /// Called when the app quits. Stops the scheduler and the catch-up counts, then saves what has not been saved yet. The token
    /// ledger is saved at most every ten minutes while it changes, so it is saved here. The other stored state is saved as it
    /// changes, and is written once more so that nothing left unsaved is lost. A quit before the saved state was read writes none
    /// of it: this run then holds only defaults, and writing them would replace the saved agents and settings. A ledger that is not
    /// saved only means that the last few minutes of logs are read again at the next launch.
    public func prepareForTermination() async {
        isTerminating = true
        stop()
        let refreshes = Array(backgroundRefreshes.values) + Array(editRefreshTasks.values)
        for task in refreshes {
            task.cancel()
        }
        for task in refreshes {
            await task.value
        }
        backgroundRefreshes.removeAll()
        editRefreshTasks.removeAll()
        for task in catchUpCounts.values {
            task.cancel()
        }
        catchUpCounts.removeAll()
        catchUpEpoch.removeAll()
        await tokenLedger.flush()
        guard hasLoaded else { return }
        persistAccounts()
        persistSettings()
        persistSnapshots()
        persistLedger()
    }

    // MARK: Loading

    /// The sentence shown while another running copy holds the data folder.
    static var dataFolderInUseMessage: String {
        String(localized: "Another copy of Cupo is already using this data folder. Quit that copy, then open Cupo again.")
    }

    /// Reads settings, accounts, snapshots and the ledger, then looks for the agents that need an answer. A first launch, which
    /// has no saved accounts, creates none: it asks about the detected agents instead. A storage failure is reported and the app
    /// carries on. A data folder held by another running copy is not read at all.
    func loadSavedState() async {
        if let claimable = storage as? DataFolderClaiming, !claimable.claimDataFolder() {
            markDataFolderInUse()
            unreadableFiles = [.accounts, .settings, .ledger]
            reportStorageError(Self.dataFolderInUseMessage, for: .accounts)
            finishLoading()
            return
        }

        do {
            let stored = try storage.loadSettings()
            isLoadingSettings = true
            settings = stored
            isLoadingSettings = false
        } catch {
            unreadableFiles.insert(.settings)
            reportStorageError(String(localized: "Cupo could not read your saved settings. Defaults are used until Cupo restarts."),
                               for: .settings)
        }

        var isFirstLaunch = false
        do {
            if let stored = try storage.loadAccounts() {
                let migrated = PlaceholderSchedules.migrated(AccountFactory.normalized(stored))
                replaceAccounts(migrated.accounts)
                if migrated.changed {
                    persistAccounts()
                }
            } else {
                isFirstLaunch = true
            }
        } catch {
            unreadableFiles.insert(.accounts)
            reportStorageError(String(localized: "Cupo could not read your saved agents, so changes to them are not saved until Cupo restarts."),
                               for: .accounts)
        }

        do {
            let stored = try storage.loadSnapshots()
            let liveIDs = Set(accounts.map(\.id))
            // A snapshot whose account no longer exists is dropped, so a deleted agent never reappears.
            replaceSnapshots(stored.filter { liveIDs.contains($0.key) })
        } catch {
            reportStorageError(String(localized: "Cupo could not read the latest usage numbers."), for: .snapshots)
        }

        do {
            ledger = try storage.loadNotificationLedger()
        } catch {
            unreadableFiles.insert(.ledger)
            reportStorageError(String(localized: "Cupo could not read its notification history. Notifications may repeat until Cupo restarts."),
                               for: .ledger)
        }
        reportLoadNotices()

        await discoverAfterLoading(isFirstLaunch: isFirstLaunch)
        finishLoading()
    }

    /// Shows the sentences the storage reports about saved data it left out. The storage returns each one once,
    /// and the notices stay in force until the app quits.
    func reportLoadNotices() {
        let notices = storage.consumeLoadNotices()
        guard !notices.isEmpty else { return }
        loadNotices.append(contentsOf: notices)
        refreshStorageErrorMessage()
    }
}
