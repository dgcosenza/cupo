import Foundation
import CupoCore

/// Grok Bot usage, read from the weekly-usage cache that the Grok Bot desktop app keeps on disk.
///
/// No network request and no helper process: the cache holds the app’s own last reading, which is shown as it is.
public struct GrokBotProvider: UsageProvider {
    public let kind: ProviderKind = .grokBot

    /// Creates the provider. It holds no state, so one instance serves every account.
    public init() {}

    /// Found when the app’s `sand-client-persistence` folder exists. Offline: it reads no file and starts no process.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        let folder = GrokBotCacheFiles.folder(supportPath: nil, in: environment)
        guard environment.files.fileExists(at: folder) else {
            return .notFound(GrokBotMessages.notInstalled)
        }
        return .found(GrokBotMessages.detected)
    }

    /// Reads the account’s last Grok Bot reading from the cache. Throws `ProviderError` for every failure.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let folder = GrokBotCacheFiles.folder(supportPath: account.setting(ProviderSettingKey.supportPath), in: environment)
        guard environment.files.fileExists(at: folder) else {
            throw ProviderError.notInstalled(GrokBotMessages.notInstalled)
        }
        let newest: GrokBotCacheFiles.Entry?
        do {
            newest = try GrokBotCacheFiles.newestWeeklyUsageEntry(in: folder, files: environment.files)
        } catch {
            throw ProviderError.invalidResponse(GrokBotMessages.unreadable)
        }
        guard let newest else {
            throw ProviderError.unavailable(GrokBotMessages.noReading)
        }
        let data: Data
        do {
            data = try environment.files.contents(of: newest.url)
        } catch {
            throw ProviderError.invalidResponse(GrokBotMessages.unreadable)
        }
        let payload: Data
        switch newest.format {
        case .blob:
            payload = data
        case .kblob:
            guard let stripped = GrokBotCacheFiles.kblobPayload(from: data) else {
                throw ProviderError.invalidResponse(GrokBotMessages.unreadable)
            }
            payload = stripped
        }
        return try GrokBotUsageMapper.reading(from: payload)
    }
}
