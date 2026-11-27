import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Offline detection of the SiliconFlow API key, and the provider’s identity in the live registry.
@Suite struct SiliconFlowDetectTests {
    @Test func aKeyInTheKeychainIsDetected() async {
        let rig = SiliconFlowRig()
        rig.installKey()
        let result = await SiliconFlowProvider().detect(in: rig.environment)
        #expect(result == .found("A SiliconFlow API key was found in the macOS keychain."))
    }

    @Test func aMissingKeyIsNotDetected() async {
        let rig = SiliconFlowRig()
        let result = await SiliconFlowProvider().detect(in: rig.environment)
        #expect(result == .notFound("SiliconFlow is not set up. Add a SiliconFlow API key to the macOS keychain."))
    }

    @Test func detectionMakesNoRequestAndDoesNotReadTheSecret() async {
        let rig = SiliconFlowRig()
        rig.installKey()
        rig.answerUserInfo()
        _ = await SiliconFlowProvider().detect(in: rig.environment)
        #expect(rig.parts.http.requests.isEmpty)
        #expect(rig.parts.keychain.secretReadCount == 0)
    }

    @Test func theProviderReportsItsKind() {
        #expect(SiliconFlowProvider().kind == .siliconFlow)
    }

    @Test func theLiveRegistryReadsSiliconFlow() {
        #expect(LiveProviders.registry().provider(for: .siliconFlow)?.kind == .siliconFlow)
    }
}
