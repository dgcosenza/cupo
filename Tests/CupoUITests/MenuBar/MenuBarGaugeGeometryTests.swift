import CoreGraphics
import Testing
import CupoCore
@testable import CupoUI

@Suite("Menu bar gauge geometry")
struct MenuBarGaugeGeometryTests {
    /// Equal within floating-point noise, since a share of a turn is a product of 3.6.
    private func near(_ value: CGFloat, _ expected: CGFloat) -> Bool {
        abs(value - expected) < 1e-9
    }

    @Test("The arc starts at 12 o'clock and an empty gauge has no sweep")
    func startsAtTwelveOClock() {
        #expect(MenuBarGaugeGeometry.startAngle == 90)
        #expect(near(MenuBarGaugeGeometry.sweep(percent: 0), 0))
        #expect(near(MenuBarGaugeGeometry.endAngle(percent: 0), 90))
    }

    @Test("The arc runs clockwise, so its end falls from 12 o'clock as usage grows")
    func runsClockwise() {
        // 25% ends at 3 o'clock, 50% at 6 o'clock and 75% at 9 o'clock: each a quarter of a turn further on.
        #expect(near(MenuBarGaugeGeometry.endAngle(percent: 25), 0))
        #expect(near(MenuBarGaugeGeometry.endAngle(percent: 50), -90))
        #expect(near(MenuBarGaugeGeometry.endAngle(percent: 75), -180))
        #expect(near(MenuBarGaugeGeometry.endAngle(percent: 100), -270))
    }

    @Test("A whole percentage covers that share of a full turn")
    func sweepIsProportional() {
        #expect(near(MenuBarGaugeGeometry.sweep(percent: 1), 3.6))
        #expect(near(MenuBarGaugeGeometry.sweep(percent: 60), 216))
        #expect(near(MenuBarGaugeGeometry.sweep(percent: 100), 360))
    }

    @Test("Usage is rounded to the nearest whole percent")
    func roundsToWholePercents() {
        #expect(MenuBarGaugeGeometry.percent(for: 0.504) == 50)
        #expect(MenuBarGaugeGeometry.percent(for: 0.9949) == 99)
        #expect(MenuBarGaugeGeometry.percent(for: 0.996) == 100)
        #expect(MenuBarGaugeGeometry.percent(for: 0.25) == 25)
    }

    @Test("A window with no reading draws the same empty gauge as nothing used")
    func noReadingIsEmpty() {
        #expect(MenuBarGaugeGeometry.percent(for: nil) == 0)
        #expect(MenuBarGaugeGeometry.percent(for: nil) == MenuBarGaugeGeometry.percent(for: 0))
    }

    @Test("Usage outside the scale, or not a number, is clamped into it")
    func clampsTheFraction() {
        #expect(MenuBarGaugeGeometry.percent(for: 1.7) == 100)
        #expect(MenuBarGaugeGeometry.percent(for: -0.3) == 0)
        #expect(MenuBarGaugeGeometry.percent(for: .nan) == 0)
    }

    @Test("A percentage outside the scale never sweeps past a full turn")
    func clampsThePercent() {
        #expect(MenuBarGaugeGeometry.clampedPercent(140) == 100)
        #expect(MenuBarGaugeGeometry.clampedPercent(-5) == 0)
        #expect(near(MenuBarGaugeGeometry.sweep(percent: 140), 360))
    }

    @Test("The ring fill matches the display mode: share left in remaining mode and share used in used mode")
    func fillFractionMatchesDisplayMode() {
        #expect(MenuBarGaugeGeometry.fillFraction(usedFraction: nil, mode: .remaining) == nil)
        #expect(MenuBarGaugeGeometry.fillFraction(usedFraction: nil, mode: .used) == nil)
        #expect(MenuBarGaugeGeometry.percent(for: MenuBarGaugeGeometry.fillFraction(usedFraction: 0.93, mode: .remaining)) == 7)
        #expect(MenuBarGaugeGeometry.percent(for: MenuBarGaugeGeometry.fillFraction(usedFraction: 0.93, mode: .used)) == 93)
        #expect(MenuBarGaugeGeometry.percent(for: MenuBarGaugeGeometry.fillFraction(usedFraction: 0, mode: .remaining)) == 100)
        #expect(MenuBarGaugeGeometry.percent(for: MenuBarGaugeGeometry.fillFraction(usedFraction: 1, mode: .remaining)) == 0)
    }
}
