import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Registration and baseline behavior for every shipped declarative provider.
@Suite struct DeclarativeProviderRegistrationTests {
    private static let specs = DeclarativeProvider.shippedSpecs

    @Test func everyShippedSpecCanBeParsed() throws {
        for spec in Self.specs {
            do {
                _ = try DeclarativeProvider(spec: spec)
            } catch {
                Issue.record("Failed to parse \(spec.definitionID): \(error)")
            }
        }
    }

    @Test func everyShippedSpecHasARegisteredProviderAndDescriptor() {
        let registry = LiveProviders.registry()
        for spec in Self.specs {
            let provider = registry.provider(for: spec.kind)
            #expect(provider != nil, "\(spec.definitionID) should be registered")
            #expect(provider?.kind == spec.kind)

            let descriptor = ProviderCatalog.descriptor(for: spec.kind)
            #expect(descriptor.kind == spec.kind)
            #expect(descriptor.settingsFields.contains(where: { $0.key == ProviderSettingKey.keychainService }))
        }
    }

    @Test func detectReportsFoundWhenKeychainItemExists() async throws {
        for spec in Self.specs {
            let parts = TestEnvironment.make()
            parts.keychain.setItem(service: spec.defaultKeychainService, secret: "fixture-secret")
            let provider = try DeclarativeProvider(spec: spec)
            let result = await provider.detect(in: parts.environment)
            #expect(result.isDetected, "\(spec.definitionID) should detect a keychain item")
        }
    }

    @Test func detectReportsNotFoundWhenKeychainItemIsMissing() async throws {
        for spec in Self.specs {
            let parts = TestEnvironment.make()
            let provider = try DeclarativeProvider(spec: spec)
            let result = await provider.detect(in: parts.environment)
            #expect(!result.isDetected, "\(spec.definitionID) should not detect without a keychain item")
        }
    }

    @Test func missingKeyThrowsNotInstalled() async throws {
        for spec in Self.specs {
            let parts = TestEnvironment.make()
            let provider = try DeclarativeProvider(spec: spec)
            let account = AgentAccount(name: spec.definitionID, provider: spec.kind)
            do {
                _ = try await provider.fetchUsage(for: account, in: parts.environment)
                #expect(Bool(false), "\(spec.definitionID) should throw when key is missing")
            } catch let error as ProviderError {
                switch error {
                case .notInstalled, .needsAuthentication:
                    break
                default:
                    #expect(Bool(false), "\(spec.definitionID) missing key should map to notInstalled/needsAuthentication, got \(error)")
                }
            } catch {
                #expect(Bool(false), "\(spec.definitionID) threw unexpected error: \(error)")
            }
        }
    }

    @Test func statusErrorsMapToProviderErrorCases() async throws {
        for spec in Self.specs {
            let definition = try DeclarativeDefinition.parse(spec.definitionData)
            let request = try #require(definition.requests.first)
            let fragment = urlFragment(for: request.urlTemplate)

            try await assertStatusMapping(spec: spec, definition: definition, fragment: fragment, status: 401, headers: [:], expected: .needsAuthentication)
            try await assertStatusMapping(spec: spec, definition: definition, fragment: fragment, status: 403, headers: [:], expected: .needsAuthentication)
            try await assertStatusMapping(spec: spec, definition: definition, fragment: fragment, status: 429, headers: ["retry-after": "120"], expected: .rateLimited(retryAfter: 120))
            try await assertStatusMapping(spec: spec, definition: definition, fragment: fragment, status: 503, headers: [:], expected: .network)
        }
    }

    private enum ExpectedError {
        case needsAuthentication
        case rateLimited(retryAfter: TimeInterval)
        case network
        case unavailable
        case invalidResponse
    }

    private func assertStatusMapping(
        spec: DeclarativeProvider.ShippedSpec,
        definition: DeclarativeDefinition,
        fragment: String,
        status: Int,
        headers: [String: String],
        expected: ExpectedError
    ) async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: spec.defaultKeychainService, secret: "fixture-secret")
        let account = AgentAccount(
            name: spec.definitionID,
            provider: spec.kind,
            settings: [ProviderSettingKey.keychainService: spec.defaultKeychainService, "teamId": "team-test"]
        )
        // Register all requests to return the status, so multi-request definitions don't fall through.
        for request in definition.requests {
            let frag = urlFragment(for: request.urlTemplate)
            parts.http.on(request.method, urlContaining: frag) { _ in
                HTTPResponse(status: status, headers: headers, body: Data(#"{"error":"test"}"#.utf8))
            }
        }
        let provider = try DeclarativeProvider(spec: spec)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            #expect(Bool(false), "\(spec.definitionID) status \(status) should throw")
        } catch let error as ProviderError {
            switch (expected, error) {
            case (.needsAuthentication, .needsAuthentication):
                break
            case (.network, .network):
                break
            case (.unavailable, .unavailable):
                break
            case (.invalidResponse, .invalidResponse):
                break
            case (.rateLimited(let expectedRetry), .rateLimited(let actual)):
                let actualValue = try #require(actual, "\(spec.definitionID) should include retryAfter")
                #expect(abs(actualValue - expectedRetry) < 0.001, "\(spec.definitionID) retryAfter")
            default:
                #expect(Bool(false), "\(spec.definitionID) status \(status) mapped to \(error), expected \(expected)")
            }
        } catch {
            #expect(Bool(false), "\(spec.definitionID) status \(status) threw unexpected \(error)")
        }
    }

    private func urlFragment(for template: String) -> String {
        let resolved = template.replacingOccurrences(of: "{{setting:teamId}}", with: "team-test")
        return URL(string: resolved)?.host ?? resolved
    }
}
