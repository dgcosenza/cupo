import Foundation
import CupoCore

/// A production `UsageProvider` that reads one schema 1 declarative definition.
///
/// The provider reads the API key from the macOS keychain, performs the definition's HTTPS requests
/// through `environment.http`, and maps the response with the generic declarative evaluator. It never
/// logs or persists the key.
public struct DeclarativeProvider: UsageProvider {
    public let kind: ProviderKind
    public let defaultKeychainService: String
    public let definition: DeclarativeDefinition

    public init(kind: ProviderKind, definition: DeclarativeDefinition, defaultKeychainService: String) {
        self.kind = kind
        self.definition = definition
        self.defaultKeychainService = defaultKeychainService
    }

    /// Creates a provider from an embedded definition. The definition must be valid; an invalid
    /// embedded definition is a programming error caught by tests.
    public init(spec: ShippedSpec) throws {
        self.kind = spec.kind
        self.defaultKeychainService = spec.defaultKeychainService
        self.definition = try DeclarativeDefinition.parse(spec.definitionData)
    }

    /// One shipped declarative definition and the identity Cupo uses for it.
    public struct ShippedSpec: Sendable {
        public var kind: ProviderKind
        public var definitionID: String
        public var defaultKeychainService: String
        public var definitionData: Data

        public init(kind: ProviderKind, definitionID: String, defaultKeychainService: String, definitionData: Data) {
            self.kind = kind
            self.definitionID = definitionID
            self.defaultKeychainService = defaultKeychainService
            self.definitionData = definitionData
        }
    }

    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        await DeclarativeKey.detect(service: defaultKeychainService, in: environment)
    }

    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let secret = try await DeclarativeKey.read(
            for: account,
            defaultService: defaultKeychainService,
            in: environment
        )
        let settings = account.settings
        let result = try await DeclarativeEvaluator.read(
            definition: definition,
            secret: secret,
            settings: settings,
            using: environment.http,
            now: environment.now()
        )
        return ProviderReading(
            windows: result.windows,
            planName: result.planName,
            accountLabel: nil,
            facts: result.facts,
            source: .liveAPI
        )
    }
}

enum DeclarativeKey {
    static func read(for account: AgentAccount, defaultService: String, in environment: ProviderEnvironment) async throws -> String {
        let service = account.setting(ProviderSettingKey.keychainService) ?? defaultService
        if let secret = try await environment.keychain.genericPassword(service: service, account: nil),
           let key = String(data: secret, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !key.isEmpty {
            return key
        }
        throw ProviderError.notInstalled(needsKeyMessage(service: service))
    }

    static func detect(service: String, in environment: ProviderEnvironment) async -> DetectionResult {
        let present: Bool
        if let presence = environment.keychain as? any KeychainPresenceChecking {
            present = (try? await presence.hasGenericPassword(service: service, account: nil)) ?? false
        } else {
            present = (try? await environment.keychain.genericPassword(service: service, account: nil)) != nil
        }
        if present {
            return .found("An API key was found in the macOS keychain.")
        }
        return .notFound("No API key was found in the macOS keychain.")
    }

    static func needsKeyMessage(service: String) -> String {
        "Add an API key to the macOS keychain service \"\(service)\" to use this agent."
    }
}
