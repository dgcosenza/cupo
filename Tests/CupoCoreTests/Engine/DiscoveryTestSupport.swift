import Foundation
import CupoTestSupport
@testable import CupoCore

/// An app model over scripted providers, with a fake file system and fake processes that the test sets up, so that the
/// detection of agent templates can be exercised. Nothing reaches the real Mac.
@MainActor
final class DiscoveryHarness {
    let clock: EngineClock
    let script: EngineScript
    let files: InMemoryFileAccess
    let processes: FakeProcessRunner
    let model: AppModel

    /// - Parameters:
    ///   - kinds: The provider kinds the registry holds. Each answers its detection as `detections` says.
    ///   - isDemo: Whether the model runs in demo mode.
    init(storage: any AppStorage, kinds: [ProviderKind] = [.codex], detections: [ProviderKind: DetectionResult] = [:],
         isDemo: Bool = false) {
        let clock = EngineClock(EngineFixtures.start)
        let script = EngineScript()
        let files = InMemoryFileAccess()
        let processes = FakeProcessRunner()
        self.clock = clock
        self.script = script
        self.files = files
        self.processes = processes
        let environment = ProviderEnvironment(
            http: EngineNoHTTP(), files: files, keychain: EngineNoKeychain(), processes: processes,
            homeDirectory: TestEnvironment.home, now: { clock.now })
        let providers: [any UsageProvider] = kinds.map { kind in
            EngineScriptedProvider(kind: kind, script: script,
                                   detection: detections[kind] ?? .notFound("Engine test agent is not installed."))
        }
        model = AppModel(registry: ProviderRegistry(providers), storage: storage, environment: environment,
                         isDemo: isDemo, tickInterval: 3600)
    }

    /// Places the application bundle `name`, such as `Cursor.app`, in `/Applications`.
    func installApplication(_ name: String) {
        files.setFile(URL(fileURLWithPath: "/Applications/\(name)/Contents/Info.plist"), "")
    }

    /// Places a file or folder at `path`, relative to the fake home folder.
    func placeInHome(_ path: String) {
        files.setFile(TestEnvironment.home.appendingPathComponent(path), "")
    }

    /// Makes the command `name` available on the tool search path.
    func installCommand(_ name: String) {
        processes.setTool(name, at: URL(fileURLWithPath: "/usr/local/bin/\(name)"))
    }
}

/// A detection that found the agent, with the sentence the tests compare.
let engineFound = DetectionResult.found("Signed in.")

/// The settings of a user who finished onboarding: every provider kind and template was offered, except those named.
func onboardedSettings(unofferedKinds: [ProviderKind] = [], unofferedTemplates: [String] = []) -> AppSettings {
    var settings = AppSettings()
    settings.hasCompletedOnboarding = true
    settings.offeredProviders = ProviderCatalog.all.map(\.kind)
        .filter { !unofferedKinds.contains($0) }
        .map(\.rawValue)
    settings.offeredTemplates = AgentTemplateCatalog.all.map(\.id)
        .filter { !unofferedTemplates.contains($0) }
    return settings
}
