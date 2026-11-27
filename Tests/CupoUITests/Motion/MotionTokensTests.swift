import SwiftUI
import Testing
@testable import CupoUI

@Suite("Motion tokens and the rule that resolves them")
struct MotionTokensTests {
    @Test("Each token is the spring or ease that the design names")
    func tokenValues() {
        #expect(Motion.press == .spring(response: 0.22, dampingFraction: 0.70))
        #expect(Motion.hover == .easeOut(duration: 0.16))
        #expect(Motion.state == .spring(response: 0.38, dampingFraction: 0.82))
        #expect(Motion.gauge == .spring(response: 0.70, dampingFraction: 0.86))
        #expect(Motion.appear == .easeOut(duration: 0.28))
        #expect(Motion.reducedFade == .easeOut(duration: 0.12))
    }

    @Test("Resolving a token: motion off gives no animation, Reduce Motion gives the short fade, and otherwise the token")
    func resolvedForAllCombinations() {
        #expect(Motion.resolved(Motion.state, reduceMotion: false, enabled: true) == Motion.state)
        #expect(Motion.resolved(Motion.state, reduceMotion: true, enabled: true) == Motion.reducedFade)
        #expect(Motion.resolved(Motion.state, reduceMotion: false, enabled: false) == nil)
        #expect(Motion.resolved(Motion.state, reduceMotion: true, enabled: false) == nil)
    }

    @Test("The stagger is 35 ms per item, and the ninth and later items start together")
    func staggerIsCapped() {
        #expect(Motion.stagger(index: 0) == 0)
        #expect(abs(Motion.stagger(index: 3) - 0.105) < 1e-9)
        #expect(abs(Motion.stagger(index: 8) - 0.28) < 1e-9)
        #expect(abs(Motion.stagger(index: 20) - 0.28) < 1e-9)
        #expect(Motion.stagger(index: -4) == 0)
    }

    @Test("A policy allows movement only when motion is on and Reduce Motion is off")
    func policyAllowsMovementOnlyWhenBothAllow() {
        #expect(MotionPolicy(reduceMotion: false, isEnabled: true).allowsMovement)
        #expect(MotionPolicy(reduceMotion: true, isEnabled: true).allowsMovement == false)
        #expect(MotionPolicy(reduceMotion: false, isEnabled: false).allowsMovement == false)
        #expect(MotionPolicy(reduceMotion: true, isEnabled: false).allowsMovement == false)
    }

    @Test("A movement animation is kept when movement is allowed and dropped otherwise, while a fade survives Reduce Motion")
    func movementAndFadeDifferUnderReduceMotion() {
        let reduced = MotionPolicy(reduceMotion: true, isEnabled: true)
        #expect(reduced.movement(Motion.gauge) == nil)
        #expect(reduced.animation(Motion.gauge) == Motion.reducedFade)
        let full = MotionPolicy(reduceMotion: false, isEnabled: true)
        #expect(full.movement(Motion.gauge) == Motion.gauge)
        #expect(MotionPolicy(reduceMotion: false, isEnabled: false).movement(Motion.gauge) == nil)
    }
}
