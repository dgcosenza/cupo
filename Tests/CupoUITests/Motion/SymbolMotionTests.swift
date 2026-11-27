import Testing
@testable import CupoUI

@Suite("The symbol motion table")
struct SymbolMotionTests {
    @Test("Every role has an effect, so no symbol is left without its motion")
    func everyRoleHasAnEffect() {
        let effects = SymbolMotionRole.allCases.map(\.effect)
        #expect(effects.count == SymbolMotionRole.allCases.count)
        #expect(SymbolMotionRole.allCases.count == 9)
    }

    @Test("Each role plays the effect the design gives it")
    func roleEffects() {
        #expect(SymbolMotionRole.refresh.effect == .rotate)
        #expect(SymbolMotionRole.add.effect == .bounce)
        #expect(SymbolMotionRole.remove.effect == .bounceDown)
        #expect(SymbolMotionRole.edit.effect == .wiggle)
        #expect(SymbolMotionRole.notify.effect == .wiggle)
        #expect(SymbolMotionRole.success.effect == .bounce)
        #expect(SymbolMotionRole.failure.effect == .wiggle)
        #expect(SymbolMotionRole.openLink.effect == .bounceUp)
        #expect(SymbolMotionRole.attention.effect == .pulse)
    }

    @Test("Only the refresh arrow keeps moving while its activity lasts, and it is the only role that does")
    func onlyRefreshRunsWhileActive() {
        let runners = SymbolMotionRole.allCases.filter(\.runsWhileActive)
        #expect(runners == [.refresh])
        #expect(SymbolMotionRole.refresh.effect == .rotate)
    }

    @Test("A moving symbol stands still at rest, when it is not active, and whenever movement is not allowed")
    func keepsMovingRules() {
        let allowed = MotionPolicy(reduceMotion: false, isEnabled: true)
        #expect(SymbolMotionRole.refresh.keepsMoving(isActive: true, policy: allowed))
        #expect(SymbolMotionRole.refresh.keepsMoving(isActive: false, policy: allowed) == false)
        #expect(SymbolMotionRole.refresh.keepsMoving(isActive: true,
                                                     policy: MotionPolicy(reduceMotion: true, isEnabled: true)) == false)
        #expect(SymbolMotionRole.refresh.keepsMoving(isActive: true,
                                                     policy: MotionPolicy(reduceMotion: false, isEnabled: false)) == false)
        #expect(SymbolMotionRole.add.keepsMoving(isActive: true, policy: allowed) == false)
    }
}
