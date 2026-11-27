import CoreGraphics
import Testing
@testable import CupoUI

@Suite("SVG paths")
struct SVGPathTests {
    @Test("Absolute commands draw where they say")
    func absolute() {
        let box = CGPath.svg("M10 10H30V40L10 40Z").boundingBoxOfPath
        #expect(box == CGRect(x: 10, y: 10, width: 20, height: 30))
    }

    @Test("Relative commands are read from the current point")
    func relative() {
        let box = CGPath.svg("m10 10h20v20l-20 0z").boundingBoxOfPath
        #expect(box == CGRect(x: 10, y: 10, width: 20, height: 20))
    }

    @Test("A moveto’s later coordinate pairs are linetos, as SVG reads them")
    func implicitLinetos() {
        let box = CGPath.svg("M0 0 10 10 20 0").boundingBoxOfPath
        #expect(box == CGRect(x: 0, y: 0, width: 20, height: 10))
    }

    @Test("Cubic curves are read, and a smooth curve reflects the last control point")
    func curves() {
        let box = CGPath.svg("M0 20C10 0 20 0 30 20S50 40 60 20").boundingBoxOfPath
        #expect(abs(box.minX) < 0.001)
        #expect(abs(box.width - 60) < 0.01)
        #expect(abs(box.minY - 5) < 0.01)
        #expect(abs(box.height - 30) < 0.01)
    }
}
