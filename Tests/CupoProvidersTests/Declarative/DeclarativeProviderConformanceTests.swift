import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Runs every shipped declarative definition's conformance cases through the production `DeclarativeProvider`.
@Suite struct DeclarativeProviderConformanceTests {
    private static let fixtureSecret = "declarative-fixture-secret-do-not-log"

    @Test func shippedDefinitionsPassTheirConformanceCasesThroughTheProductionProvider() async throws {
        let specs = DeclarativeProvider.shippedSpecs
        #expect(!specs.isEmpty)

        for spec in specs {
            try await Self.runConformance(for: spec)
        }
    }

    @Test func eachShippedDeclarativeProviderIsRegistered() throws {
        let registry = LiveProviders.registry()
        for spec in DeclarativeProvider.shippedSpecs {
            let provider = registry.provider(for: spec.kind)
            #expect(provider != nil)
            #expect(provider?.kind == spec.kind)
        }
    }

    @Test func shippedDeclarativeProvidersAppearInCatalogAsExperimental() {
        for spec in DeclarativeProvider.shippedSpecs {
            let descriptor = ProviderCatalog.descriptor(for: spec.kind)
            #expect(descriptor.kind == spec.kind)
            #expect(descriptor.summary.localizedCaseInsensitiveContains("Experimental"))
            #expect(descriptor.isManuallyTracked == false)
            #expect(descriptor.settingsFields.contains(where: { $0.key == ProviderSettingKey.keychainService }))
        }
    }

    private static func runConformance(for spec: DeclarativeProvider.ShippedSpec) async throws {
        let definition = try DeclarativeDefinition.parse(spec.definitionData)
        let directory = repositoryRoot.appendingPathComponent("providers/conformance/\(spec.definitionID)", isDirectory: true)
        let fixtureURLs = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        #expect(!fixtureURLs.isEmpty, "No conformance fixtures found for \(spec.definitionID)")

        var sawExpectRequests = false
        for url in fixtureURLs {
            let fixture = try ConformanceFixture.parse(Data(contentsOf: url))
            let provider = try DeclarativeProvider(spec: spec)
            let account = AgentAccount(
                name: "Fixture",
                provider: spec.kind,
                settings: fixture.settings.merging([ProviderSettingKey.keychainService: spec.defaultKeychainService]) { current, _ in current }
            )
            let http = FakeHTTPClient()
            registerResponses(fixture: fixture, definition: definition, on: http)
            let keychain = FakeKeychain()
            keychain.setItem(service: spec.defaultKeychainService, account: nil, secret: fixtureSecret)
            let environment = ProviderEnvironment(
                http: http,
                files: InMemoryFileAccess(),
                keychain: keychain,
                processes: FakeProcessRunner(),
                homeDirectory: TestEnvironment.home,
                now: { fixture.now }
            )

            let outcome = await Self.outcome(provider: provider, account: account, environment: environment)
            Self.assertOutcome(outcome, matches: fixture, name: url.lastPathComponent, definitionID: spec.definitionID)

            if let expectedRequests = fixture.expectRequests {
                sawExpectRequests = true
                let redacted = http.requests.map { redactedRequest($0, secret: fixtureSecret) }
                #expect(redacted.count == expectedRequests.count, "\(spec.definitionID)/\(url.lastPathComponent): request count")
                for (actual, expected) in zip(redacted, expectedRequests) {
                    #expect(actual.method == expected.method)
                    #expect(actual.url == expected.url)
                    #expect(actual.headers == expected.headers)
                    #expect(actual.body == expected.body)
                }
            }

            for request in http.requests {
                #expect(!request.url.absoluteString.contains(fixtureSecret))
            }
        }
        #expect(sawExpectRequests, "\(spec.definitionID) should have at least one expectRequests case")
    }

    private static func outcome(
        provider: DeclarativeProvider,
        account: AgentAccount,
        environment: ProviderEnvironment
    ) async -> Result<ProviderReading, ProviderError> {
        do {
            return .success(try await provider.fetchUsage(for: account, in: environment))
        } catch let error as ProviderError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.network("Unexpected cancellation in offline fixture."))
        } catch {
            return .failure(.invalidResponse("Unexpected failure in offline fixture."))
        }
    }

    private static func assertOutcome(
        _ outcome: Result<ProviderReading, ProviderError>,
        matches fixture: ConformanceFixture,
        name: String,
        definitionID: String
    ) {
        switch (fixture.expect, outcome) {
        case (.error(let expectedName, let retryAfter), .failure(let error)):
            #expect(Self.matches(error, name: expectedName, retryAfterSeconds: retryAfter), "\(definitionID)/\(name): expected \(expectedName), got \(error)")
        case (.reading(let expected), .success(let reading)):
            if let expectedPlan = expected.plan {
                #expect(reading.planName == expectedPlan, "\(definitionID)/\(name): plan")
            }
            if let expectedWindows = expected.windows {
                #expect(reading.windows.count == expectedWindows.count, "\(definitionID)/\(name): window count")
                for (window, exp) in zip(reading.windows, expectedWindows) {
                    #expect(window.id == exp.id, "\(definitionID)/\(name): window id")
                    #expect(window.title == exp.title, "\(definitionID)/\(name): window title")
                    if let expectedKind = exp.kind {
                        #expect(window.kind == Self.windowKind(expectedKind), "\(definitionID)/\(name): window kind \(exp.id)")
                    }
                    #expect(abs(window.usedFraction - exp.usedFraction) < 0.000_000_001, "\(definitionID)/\(name): usedFraction \(exp.id)")
                    #expect(window.resetsAt == exp.resetsAt, "\(definitionID)/\(name): resetsAt \(exp.id)")
                    #expect(window.duration == exp.durationSeconds.map { TimeInterval($0) }, "\(definitionID)/\(name): duration \(exp.id)")
                    #expect(window.note == exp.note, "\(definitionID)/\(name): note \(exp.id)")
                    if let group = exp.group {
                        #expect(window.group == group, "\(definitionID)/\(name): group \(exp.id)")
                    }
                }
            }
            if let expectedFacts = expected.facts {
                #expect(reading.facts.count == expectedFacts.count, "\(definitionID)/\(name): fact count")
                for (fact, exp) in zip(reading.facts, expectedFacts) {
                    #expect(fact.label == exp.label, "\(definitionID)/\(name): fact label")
                    #expect(fact.value == exp.value, "\(definitionID)/\(name): fact value \(exp.label)")
                }
            }
        default:
            #expect(Bool(false), "\(definitionID)/\(name): wrong result kind, got \(outcome)")
        }
    }

    private static func matches(_ error: ProviderError, name: String, retryAfterSeconds: Double?) -> Bool {
        switch (name, error) {
        case ("needsAuthentication", .needsAuthentication): return true
        case ("network", .network): return true
        case ("unavailable", .unavailable): return true
        case ("invalidResponse", .invalidResponse): return true
        case ("rateLimited", .rateLimited(let actual)):
            if let retryAfterSeconds {
                guard let actual else { return false }
                return abs(actual - retryAfterSeconds) < 0.001
            }
            return true
        default:
            return false
        }
    }

    private static func windowKind(_ name: String) -> WindowKind {
        switch name {
        case "fiveHour": return .fiveHour
        case "daily": return .daily
        case "weekly": return .weekly
        case "monthly": return .monthly
        default: return .custom
        }
    }

    private static func registerResponses(fixture: ConformanceFixture, definition: DeclarativeDefinition, on http: FakeHTTPClient) {
        for request in definition.requests {
            guard let response = fixture.responses[request.id] else { continue }
            let fragment = URL(string: request.urlTemplate.replacingOccurrences(of: "{{setting:teamId}}", with: fixture.settings["teamId"] ?? ""))?.host ?? request.id
            http.on(request.method, urlContaining: fragment) { _ in
                if response.transportError {
                    throw ProviderError.network("Synthetic transport failure.")
                }
                return HTTPResponse(status: response.status, headers: response.headers, body: response.body)
            }
        }
    }

    private static func redactedRequest(_ request: HTTPRequest, secret: String) -> ExpectedRequest {
        ExpectedRequest(
            method: request.method,
            url: request.url.absoluteString,
            headers: request.headers.mapValues { $0.replacingOccurrences(of: secret, with: "<secret>") },
            body: request.body.flatMap { String(data: $0, encoding: .utf8) }
        )
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // DeclarativeProviderConformanceTests.swift
            .deletingLastPathComponent() // Declarative
            .deletingLastPathComponent() // CupoProvidersTests
            .deletingLastPathComponent() // Tests
    }
}
