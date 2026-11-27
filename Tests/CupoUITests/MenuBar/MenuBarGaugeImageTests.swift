import AppKit
import Foundation
import Testing
@testable import CupoUI

@MainActor
@Suite("Menu bar gauge image")
struct MenuBarGaugeImageTests {
    /// Pixels per point of the bitmap the gauge is drawn into, as on a Retina screen.
    private let scale = 4

    @Test("The gauge is a template image of the menu bar glyph size")
    func isATemplateOfTheGlyphSize() {
        let image = MenuBarGaugeImage.make(usedFraction: 0.42)
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 18, height: 18))
    }

    @Test("One image is kept for each whole percentage, and the empty gauge is the gauge at 0%")
    func cachesPerRoundedPercent() {
        #expect(MenuBarGaugeImage.make(usedFraction: 0.5) === MenuBarGaugeImage.make(usedFraction: 0.504))
        #expect(MenuBarGaugeImage.make(usedFraction: 0.5) !== MenuBarGaugeImage.make(usedFraction: 0.6))
        #expect(MenuBarGaugeImage.make(usedFraction: nil) === MenuBarGaugeImage.make(usedFraction: 0))
    }

    @Test("The arc starts at 12 o'clock and runs clockwise, and the track shows the rest of the ring")
    func arcStartsAtTheTopAndRunsClockwise() throws {
        let bitmap = try #require(render(percent: 25))
        // The first quarter, from 12 to 3 o'clock, is used.
        #expect(alpha(bitmap, angle: 45) > 0.9)
        #expect(alpha(bitmap, angle: 75) > 0.9)
        // The rest of the ring is only the track, at 35% alpha: the lower half and the 11 o'clock side.
        #expect(alpha(bitmap, angle: 180) < 0.5)
        #expect(alpha(bitmap, angle: 225) < 0.5)
        #expect(alpha(bitmap, angle: 315) < 0.5)
    }

    @Test("The arc has round caps at both ends")
    func arcEndsAreRound() throws {
        let bitmap = try #require(render(percent: 25))
        // A butt cap would stop exactly at 12 and at 3 o'clock. A round cap reaches a little beyond both ends.
        #expect(alpha(bitmap, angle: 354) > 0.9)
        #expect(alpha(bitmap, angle: 96) > 0.9)
    }

    @Test("The caps are round, not square: the corners a square cap would fill beyond each end stay unpainted")
    func capsAreRoundNotSquare() throws {
        let bitmap = try #require(render(percent: 25))
        // The arc’s centreline ends at (16, 9), 3 o'clock, and starts at (9, 16), 12 o'clock. A round cap of radius 1.25
        // stays within 1.25 points of those ends, but a square cap would paint the pixels sampled here, which are about 1.4
        // points away, just past the end and just past the start. Only the 35% track shows there.
        #expect(alpha(bitmap, x: 17.1, y: 7.9) < 0.6)
        #expect(alpha(bitmap, x: 7.9, y: 17.1) < 0.6)
    }

    @Test("A larger share covers more of the ring and keeps the same start")
    func largerShareCoversMore() throws {
        let bitmap = try #require(render(percent: 60))
        #expect(alpha(bitmap, angle: 200) > 0.9)
        #expect(alpha(bitmap, angle: 5) > 0.9)
        #expect(alpha(bitmap, angle: 240) < 0.5)
        #expect(alpha(bitmap, angle: 300) < 0.5)
    }

    @Test("A full gauge is a closed ring, and an empty one is the track alone")
    func fullAndEmptyGauges() throws {
        let full = try #require(render(percent: 100))
        for angle in [0.0, 90, 180, 270, 315] {
            #expect(alpha(full, angle: angle) > 0.9)
        }
        let empty = try #require(render(percent: 0))
        #expect(alpha(empty, angle: 0) < 0.5)
        #expect(alpha(empty, angle: 45) < 0.5)
        #expect(alpha(empty, angle: 180) < 0.5)
    }

    /// The gauge at `percent`, drawn into a transparent bitmap of `scale` pixels per point. The drawing itself is sampled,
    /// because drawing the template image would have AppKit tint it, and the tint is the system’s job, not the gauge’s.
    private func render(percent: Int) -> NSBitmapImageRep? {
        let side = Int(MenuBarGaugeGeometry.side)
        let pixels = side * scale
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        // The size is set before the context is made. Setting it afterwards detaches the context from the pixels, and the
        // gauge would be drawn nowhere.
        bitmap.size = NSSize(width: side, height: side)
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            return nil
        }
        let saved = NSGraphicsContext.current
        NSGraphicsContext.current = context
        MenuBarGaugeDrawing.draw(percent: percent)
        NSGraphicsContext.current = saved
        return bitmap
    }

    /// The opacity of the pixel on the middle of the stroke, `angle` degrees clockwise from 12 o'clock.
    private func alpha(_ bitmap: NSBitmapImageRep, angle: Double) -> CGFloat {
        let side = Double(MenuBarGaugeGeometry.side)
        let radians = angle * .pi / 180
        let x = side / 2 + Double(MenuBarGaugeGeometry.radius) * sin(radians)
        // Drawing coordinates grow upward; bitmap rows grow downward.
        let y = side / 2 + Double(MenuBarGaugeGeometry.radius) * cos(radians)
        return alpha(bitmap, x: x, y: y)
    }

    /// The opacity of the pixel that holds the point `(x, y)` in points, measured from the bottom left of the canvas.
    private func alpha(_ bitmap: NSBitmapImageRep, x: Double, y: Double) -> CGFloat {
        let side = Double(MenuBarGaugeGeometry.side)
        let column = min(bitmap.pixelsWide - 1, max(0, Int(x * Double(scale))))
        let row = min(bitmap.pixelsHigh - 1, max(0, Int((side - y) * Double(scale))))
        return bitmap.colorAt(x: column, y: row)?.alphaComponent ?? 0
    }
}
