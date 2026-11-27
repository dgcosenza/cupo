import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Offline detection of the Moonshot API key, and the provider’s identity in the live registry.
@Suite struct MoonshotDetectTests {
    @Test func aKeyInTheKeychainIsDetected() async {
        let rig = MoonshotRig()
        rig.installKey()
        let result = await MoonshotProvider().detect(in: rig.environment)
        #expect(result == .found("A Moonshot API key was found in the macOS keychain."))
    }

    @Test func aMissingKeyIsNotDetected() async {
        let rig = MoonshotRig()
        let result = await MoonshotProvider().detect(in: rig.environment)
        #expect(result == .notFound("Moonshot is not set up. Add a Moonshot API key to the macOS keychain."))
    }

    @Test func detectionMakesNoRequestAndDoesNotReadTheSecret() async {
        let rig = MoonshotRig()
        rig.installKey()
        rig.answerBalance()
        _ = await MoonshotProvider().detect(in: rig.environment)
        #expect(rig.parts.http.requests.isEmpty)
        #expect(rig.parts.keychain.secretReadCount == 0)
    }

    @Test func theProviderReportsItsKind() {
        #expect(MoonshotProvider().kind == .moonshot)
    }

    @Test func theLiveRegistryReadsMoonshot() {
        #expect(LiveProviders.registry().provider(for: .moonshot)?.kind == .moonshot)
    }
}
