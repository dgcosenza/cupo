import CoreGraphics
import CupoCore

/// The geometry of the menu bar gauge on its square canvas, in points. The arc starts at 12 o'clock and runs clockwise,
/// so its end angle falls from `startAngle` as its fill grows. Angles are in degrees, counter-clockwise from 3 o'clock,
/// the way AppKit’s arc drawing takes them.
enum MenuBarGaugeGeometry {
    /// The side of the square canvas: the size of a menu bar glyph.
    static let side: CGFloat = 18
    /// The stroke width of the track and of the arc.
    static let lineWidth: CGFloat = 2.5
    /// The radius of the stroke’s centre line. The round caps then stay inside the canvas with a margin of 0.75 points.
    static let radius: CGFloat = 7
    /// The opacity of the track, which shows the unfilled part of the ring.
    static let trackAlpha: CGFloat = 0.35
    /// 12 o'clock, where the arc starts.
    static let startAngle: CGFloat = 90

    /// The fraction the menu bar ring fills in `mode`: the remaining share in `.remaining`, the used share in `.used`,
    /// and `nil` when there is no reading.
    static func fillFraction(usedFraction: Double?, mode: UsageDisplayMode) -> Double? {
        guard let usedFraction else { return nil }
        let clamped = UnitFraction.clamped(usedFraction)
        return mode == .remaining ? 1 - clamped : clamped
    }

    /// The drawn share of a window as a whole percentage in `0...100`. A window with no reading counts as empty.
    static func percent(for usedFraction: Double?) -> Int {
        guard let usedFraction else { return 0 }
        return Int((UnitFraction.clamped(usedFraction) * 100).rounded())
    }

    /// `percent` clamped into `0...100`.
    static func clampedPercent(_ percent: Int) -> Int {
        min(100, max(0, percent))
    }

    /// The angle the arc covers, from 0 to 360 degrees.
    static func sweep(percent: Int) -> CGFloat {
        CGFloat(clampedPercent(percent)) * 3.6
    }

    /// The angle where the arc ends: the sweep measured clockwise from 12 o'clock.
    static func endAngle(percent: Int) -> CGFloat {
        startAngle - sweep(percent: percent)
    }
}
