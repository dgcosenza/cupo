import AppKit

/// The menu bar gauge as a template image. One image is kept per whole percentage, so each value is drawn once.
@MainActor
enum MenuBarGaugeImage {
    /// The images already drawn, keyed by their whole percentage.
    private static var images: [Int: NSImage] = [:]

    /// The gauge for a used fraction. A window with no reading draws the empty gauge, as nothing used does.
    static func make(usedFraction: Double?) -> NSImage {
        let percent = MenuBarGaugeGeometry.percent(for: usedFraction)
        if let cached = images[percent] {
            return cached
        }
        let side = MenuBarGaugeGeometry.side
        // The drawing handler runs at the resolution of the screen that shows the image, so the gauge is crisp on Retina.
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            MenuBarGaugeDrawing.draw(percent: percent)
            return true
        }
        image.isTemplate = true
        images[percent] = image
        return image
    }
}

/// Draws the gauge for one whole percentage. AppKit may run the drawing on any thread, so this reads no shared state.
enum MenuBarGaugeDrawing {
    /// The track in full, then the used arc on top of it. A template image is tinted by the system from its alpha alone,
    /// so the label colour serves only as the mask. Its own alpha is set on each stroke: the label colour is itself
    /// about 85% opaque, which would leave the used arc short of full strength.
    static func draw(percent: Int) {
        let side = MenuBarGaugeGeometry.side
        let radius = MenuBarGaugeGeometry.radius
        let lineWidth = MenuBarGaugeGeometry.lineWidth
        let center = NSPoint(x: side / 2, y: side / 2)
        let ring = NSRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        let mask = NSColor.labelColor

        let track = NSBezierPath(ovalIn: ring)
        track.lineWidth = lineWidth
        mask.withAlphaComponent(MenuBarGaugeGeometry.trackAlpha).setStroke()
        track.stroke()

        let whole = MenuBarGaugeGeometry.clampedPercent(percent)
        guard whole > 0 else { return }
        let arc = NSBezierPath()
        if whole == 100 {
            // A full arc has no end to place: the closed ring is drawn instead, so its two ends cannot leave a gap.
            arc.appendOval(in: ring)
        } else {
            arc.appendArc(
                withCenter: center,
                radius: radius,
                startAngle: MenuBarGaugeGeometry.startAngle,
                endAngle: MenuBarGaugeGeometry.endAngle(percent: whole),
                clockwise: true
            )
        }
        arc.lineWidth = lineWidth
        arc.lineCapStyle = .round
        mask.withAlphaComponent(1).setStroke()
        arc.stroke()
    }
}
