import Foundation
import CupoCore

/// Multi-layer usage provider for Meta Muse Code (`ProviderKind.museCode`):
/// 1. Live HTTP quota via `POST https://api.meta.ai/muse-code/key` using a `muse login` (`dca:`) credential
/// 2. `muse usage` CLI fallback (JSON or text output) when no token is directly readable
/// 3. Local session log token aggregation from `~/.local/share/muse/sessions/`
/// 4. Manual tracking fallback (5-hour & weekly windows) when unauthenticated, auto-upgrading once signed in.
public struct MuseCodeProvider: UsageProvider {
    public let kind: ProviderKind = .museCode

    public init() {}

    /// Cheap, offline detection: checks config dirs, macOS keychain presence, env vars, `muse` CLI, and local sessions.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        if MuseCodeCredentials.hasConfigFile(in: environment) {
            return .found(MuseCodeMessages.detectedConfig)
        }
        if await MuseCodeCredentials.hasKeychainEntry(in: environment) {
            return .found(MuseCodeMessages.detectedKeychain)
        }
        if MuseCodeCredentials.hasEnvironmentToken(in: environment) {
            return .found(MuseCodeMessages.detectedEnvironment)
        }
        if MuseCodeCredentials.locateCLI(for: nil, in: environment) != nil {
            return .found(MuseCodeMessages.detectedCLI)
        }
        if MuseCodeSessions.hasSessionFiles(in: environment) {
            return .found(MuseCodeMessages.detectedSessions)
        }
        return .notFound(MuseCodeMessages.notFound)
    }

    /// Reads Muse Code quota following strict precedence: Live API -> CLI (`muse usage`) -> Local sessions -> Manual tracking.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        // 1. Live HTTP quota endpoint (`POST https://api.meta.ai/muse-code/key`)
        if let credential = await MuseCodeCredentials.resolveCredential(for: account, in: environment) {
            return try await MuseCodeAPI.fetch(credential: credential, account: account, in: environment)
        }

        // 2. CLI fallback (`muse usage`) when no token could be read directly
        if let cli = MuseCodeCredentials.locateCLI(for: account, in: environment),
           let cliReading = try await MuseCodeCLI.fetch(executable: cli, account: account, in: environment) {
            return cliReading
        }

        // 3. Local session log fallback (`~/.local/share/muse/sessions/`)
        if let sessionReading = MuseCodeSessions.readFallback(for: account, in: environment) {
            return sessionReading
        }

        // 4. Manual tracking fallback when unauthenticated / not installed
        return manualFallbackReading(for: account, now: environment.now())
    }

    private func manualFallbackReading(for account: AgentAccount, now: Date) -> ProviderReading {
        let configuredPlan = MuseCodeTier.normalize(account.setting(ProviderSettingKey.planName))
        if !account.manualWindows.isEmpty, var reading = try? ManualUsageMapper.reading(for: account, now: now) {
            reading.planName = configuredPlan
            return reading
        }
        return ProviderReading(
            windows: [
                QuotaWindow(
                    id: StandardWindow.fiveHour.id,
                    kind: .fiveHour,
                    title: StandardWindow.fiveHour.title,
                    usedFraction: 0,
                    resetsAt: nil,
                    duration: StandardWindow.fiveHour.duration,
                    note: WindowNotes.notEntered,
                    reading: .missing
                ),
                QuotaWindow(
                    id: StandardWindow.weekly.id,
                    kind: .weekly,
                    title: StandardWindow.weekly.title,
                    usedFraction: 0,
                    resetsAt: nil,
                    duration: StandardWindow.weekly.duration,
                    note: WindowNotes.notEntered,
                    reading: .missing
                ),
            ],
            planName: configuredPlan,
            source: .manual,
            dataAsOf: nil
        )
    }
}
