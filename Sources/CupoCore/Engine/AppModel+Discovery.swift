import Foundation

extension AppModel {
    /// The agents that were added after the first release. A user who installed the first release was offered every other
    /// provider kind then, so these are the only kinds that are new to such a user.
    static let addedAfterFirstRelease: [ProviderKind] = [
        .geminiApp, .openCode, .gitHubCopilot, .museCode, .openRouter, .deepSeek, .moonshot, .siliconFlow,
        .synthetic, .deepInfra, .stepFun, .resembleAI, .vercelAIGateway, .zai, .hyperbolic, .xaiPrepaidBalance, .novita,
    ] + DeclarativeCatalogAdditions.descriptors.map(\.kind)

    // MARK: Discovering

    /// Finds the agents on this Mac that have no account, without adding anything and without touching `pendingDiscovery`.
    /// `.newSinceLastOffer` keeps only the kinds and templates the user was never offered; `.everything` keeps every detected
    /// agent that has no account. Provider kinds come first, in catalog order, then templates. Demo mode asks its providers,
    /// which answer with synthetic data, but never looks at the templates: demo mode reads nothing from this Mac.
    public func discoverAgents(_ scope: DiscoveryScope) async -> [DiscoveredAgent] {
        guard canTellWhichAgentsAreTracked else { return [] }
        let offered = settings
        var found: [DiscoveredAgent] = []
        for kind in ProviderCatalog.all.map(\.kind) where kind != .manual {
            guard !accounts.contains(where: { $0.provider == kind }) else { continue }
            if scope == .newSinceLastOffer, offered.offeredProviders.contains(kind.rawValue) { continue }
            guard let provider = registry.provider(for: kind) else { continue }
            let detection = await provider.detect(in: environment)
            if detection.isDetected {
                found.append(DiscoveredAgent(source: .provider(kind), detail: detection.summary))
            }
        }
        guard !isDemo else { return found }
        for template in AgentTemplateCatalog.all {
            guard !accounts.contains(where: { $0.setting(ProviderSettingKey.templateID) == template.id }) else { continue }
            if scope == .newSinceLastOffer, offered.offeredTemplates.contains(template.id) { continue }
            let detection = TemplateDetector.detect(template, in: environment)
            if detection.isDetected {
                found.append(DiscoveredAgent(source: .template(template), detail: detection.summary))
            }
        }
        return found
    }

    // MARK: Answering

    /// Adds one account for each agent in `agents`, providers first and then templates, in catalog order. An agent that already
    /// has an account, and `.manual`, is skipped. Each new enabled account starts its first refresh, once the saved state is
    /// loaded. Everything is then recorded as offered and `pendingDiscovery` is emptied. An answer to the first-launch question
    /// also completes onboarding. The accounts are saved even when none was added, so that the next launch is not taken for a
    /// first launch.
    public func addDiscoveredAgents(_ agents: [DiscoveredAgent]) {
        let scope = pendingDiscoveryScope
        var list = accounts
        var addedIDs = Set<UUID>()
        for agent in Self.inCatalogOrder(agents) {
            guard let account = makeAccount(for: agent, existing: list) else { continue }
            list.append(account)
            addedIDs.insert(account.id)
        }
        let normalized = AccountFactory.normalized(list)
        replaceAccounts(normalized)
        persistAccounts()
        if hasLoaded {
            for account in normalized where addedIDs.contains(account.id) && account.isEnabled {
                scheduleEditRefresh(for: account.id)
            }
        }
        recordEverythingOffered(completingOnboarding: scope == .firstLaunch)
        replacePendingDiscovery([], scope: nil)
    }

    /// The user declined the pending question. Everything is recorded as offered and `pendingDiscovery` is emptied, so nothing
    /// is asked again. A first-launch answer also completes onboarding and saves the accounts, which are then empty.
    public func dismissPendingDiscovery() {
        let scope = pendingDiscoveryScope
        recordEverythingOffered(completingOnboarding: scope == .firstLaunch)
        if scope == .firstLaunch {
            persistAccounts()
        }
        replacePendingDiscovery([], scope: nil)
    }

    /// Demo mode only: fills `pendingDiscovery` with `agents`, so that the sheets can be shown with synthetic data. Does nothing
    /// outside demo mode.
    public func setDemoDiscovery(_ agents: [DiscoveredAgent], scope: DiscoveryScope) {
        guard isDemo else { return }
        replacePendingDiscovery(agents, scope: scope)
    }

    // MARK: After loading

    /// Fills `pendingDiscovery` once the saved state has been read. A first launch asks about everything detected and creates no
    /// account. A later launch of a user who finished onboarding asks about what is new since the last offer; when nothing is
    /// new, everything is recorded as offered without a question. Demo mode asks nothing.
    func discoverAfterLoading(isFirstLaunch: Bool) async {
        guard !isDemo, canTellWhichAgentsAreTracked else { return }
        if isFirstLaunch {
            let found = await discoverAgents(.firstLaunch)
            replacePendingDiscovery(found, scope: .firstLaunch)
            return
        }
        guard settings.hasCompletedOnboarding else { return }
        seedOffersOfAnOlderInstall()
        let fresh = await discoverAgents(.newSinceLastOffer)
        if fresh.isEmpty {
            recordEverythingOffered(completingOnboarding: false)
            replacePendingDiscovery([], scope: nil)
        } else {
            replacePendingDiscovery(fresh, scope: .newSinceLastOffer)
        }
    }

    /// An install that finished onboarding before offers were recorded has an empty record. That user was offered the agents of
    /// the first release, so the record starts with every other provider kind. The kinds in `addedAfterFirstRelease` stay
    /// unrecorded, so that they can be offered. Templates start unrecorded, so the ones found on the Mac are offered once.
    private func seedOffersOfAnOlderInstall() {
        guard settings.offeredProviders.isEmpty else { return }
        var updated = settings
        updated.offeredProviders = ProviderCatalog.all.map(\.kind)
            .filter { !Self.addedAfterFirstRelease.contains($0) }
            .map(\.rawValue)
        settings = updated
    }

    /// Records every provider kind and every template as offered, and completes onboarding when asked. The settings are assigned
    /// once, so they are saved once.
    func recordEverythingOffered(completingOnboarding: Bool) {
        var updated = settings
        updated.markAllProvidersOffered()
        updated.markAllTemplatesOffered()
        if completingOnboarding {
            updated.hasCompletedOnboarding = true
        }
        settings = updated
    }

    // MARK: Helpers

    /// `true` when the saved agents are known, so that discovery can tell which agents already have an account. A copy whose
    /// data folder another copy holds, and a run that could not read the saved agents, offer no agent: the agent may already
    /// have an account.
    private var canTellWhichAgentsAreTracked: Bool {
        !isDataFolderInUse && !unreadableFiles.contains(.accounts)
    }

    /// The new account for `agent`, or `nil` when it cannot become one: `.manual`, or an agent that `list` already has an
    /// account for.
    private func makeAccount(for agent: DiscoveredAgent, existing list: [AgentAccount]) -> AgentAccount? {
        switch agent.source {
        case .provider(let kind):
            guard kind != .manual, !list.contains(where: { $0.provider == kind }) else { return nil }
            return AccountFactory.makeAccount(kind: kind, existing: list, now: now)
        case .template(let template):
            guard !list.contains(where: { $0.setting(ProviderSettingKey.templateID) == template.id }) else { return nil }
            return AccountFactory.makeAccount(template: template, existing: list, now: now)
        }
    }

    /// The agents with each identifier once: providers first, then templates, each group in catalog order.
    static func inCatalogOrder(_ agents: [DiscoveredAgent]) -> [DiscoveredAgent] {
        let kinds = ProviderCatalog.all.map(\.kind)
        let templates = AgentTemplateCatalog.all.map(\.id)
        func rank(_ agent: DiscoveredAgent) -> Int {
            switch agent.source {
            case .provider(let kind):
                return kinds.firstIndex(of: kind) ?? kinds.count
            case .template(let template):
                return kinds.count + (templates.firstIndex(of: template.id) ?? templates.count)
            }
        }
        var seen = Set<String>()
        let unique = agents.filter { seen.insert($0.id).inserted }
        return unique.enumerated()
            .sorted { lhs, rhs in
                let (left, right) = (rank(lhs.element), rank(rhs.element))
                return left != right ? left < right : lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}
