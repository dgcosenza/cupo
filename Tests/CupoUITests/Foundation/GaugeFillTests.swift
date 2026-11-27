import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("What a gauge draws for a window")
struct GaugeFillTests {
    @Test("A window with a current reading draws its clamped share")
    func currentReadingDrawsTheShare() {
        #expect(GaugeFill.arcFraction(usedFraction: 0.42, hasReading: true) == 0.42)
        #expect(GaugeFill.arcFraction(usedFraction: 1.7, hasReading: true) == 1)
        #expect(GaugeFill.arcFraction(usedFraction: -0.2, hasReading: true) == 0)
    }

    @Test("A window without a current reading draws no arc, because its zero means unknown and not unused")
    func unknownDrawsNoArc() {
        #expect(GaugeFill.arcFraction(usedFraction: 0, hasReading: false) == 0)
        #expect(GaugeFill.arcFraction(usedFraction: 0.9, hasReading: false) == 0)
    }

    @Test("Severity colours a current, enabled window only")
    func severityNeedsAReadingAndAnEnabledWindow() {
        #expect(GaugeFill.severity(usedFraction: 0.85, hasReading: true, isDisabled: false) == .warning)
        #expect(GaugeFill.severity(usedFraction: 0.85, hasReading: false, isDisabled: false) == nil)
        #expect(GaugeFill.severity(usedFraction: 0.85, hasReading: true, isDisabled: true) == nil)
        #expect(GaugeFill.severity(usedFraction: 0, hasReading: false, isDisabled: true) == nil)
    }

    @Test("A window that reset since its reading draws neither an arc nor a severity colour")
    func outdatedWindowIsNeutral() {
        let outdated = QuotaWindow(id: "manual:weekly", kind: .weekly, title: "Weekly", usedFraction: 0.9,
                                   resetsAt: Date(timeIntervalSince1970: 1_791_734_000), reading: .outdated)
        #expect(outdated.usedFraction == 0)
        #expect(GaugeFill.arcFraction(usedFraction: outdated.usedFraction, hasReading: outdated.hasCurrentReading) == 0)
        #expect(GaugeFill.severity(usedFraction: outdated.usedFraction, hasReading: outdated.hasCurrentReading,
                                   isDisabled: outdated.isDisabled) == nil)
    }
}
