// Draws the Cupo app icon with CoreGraphics and packs it into an .icns file.
//
//   source Scripts/env.sh && swift Scripts/make-icon.swift <out.icns> [<preview.png>]
//
// The design is laid out on a 1024-point canvas with the origin at the bottom left,
// which is how CoreGraphics draws. The context is never transformed: every length is
// scaled by hand for the pixel size being rendered, so shadow offsets and blur are in
// pixels too and no transform can scale them twice.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A failure that stops the script. Its description is the one error line that is printed.
struct IconError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

/// An sRGB colour with components in 0...1.
struct Rgb {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    init(red: CGFloat, green: CGFloat, blue: CGFloat) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(hex: Int) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255
        )
    }

    /// Linear blend towards `other`; `t` is 0 at this colour and 1 at `other`.
    func mixed(with other: Rgb, _ t: CGFloat) -> Rgb {
        Rgb(
            red: red + (other.red - red) * t,
            green: green + (other.green - green) * t,
            blue: blue + (other.blue - blue) * t
        )
    }

    func color(alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

/// Every measurement of the icon, in points of the 1024 canvas.
enum Design {
    static let canvas: CGFloat = 1024
    static let tileInset: CGFloat = 100
    static let tileCornerRadius: CGFloat = 185
    static let ringOuterDiameter: CGFloat = 520
    static let ringStroke: CGFloat = 88
    /// At 32 px and below the stroke is thickened to at least 15% of the canvas.
    static let smallRingStroke: CGFloat = 0.15 * canvas
    static let dotDiameter: CGFloat = 64
    /// The gauge starts at 12 o'clock and sweeps clockwise through 3, 6 and ends at 9.
    static let arcSweep: CGFloat = 1.5 * .pi
    /// Short segments with interpolated colour: 0.25 degrees each.
    static let arcSegments = 1080
    /// Fraction of the sweep each segment overlaps the next, which hides hairline seams.
    static let segmentOverlap: CGFloat = 0.002
    static let shadowOffsetY: CGFloat = -12
    static let shadowBlur: CGFloat = 24
    static let shadowAlpha: CGFloat = 0.35
    static let glowRadius: CGFloat = 480
    static let glowAlpha: CGFloat = 0.35
    static let trackAlpha: CGFloat = 0.14

    static let indigo = Rgb(hex: 0x23265A)
    static let navy = Rgb(hex: 0x0A0B1E)
    static let glow = Rgb(hex: 0x5B61D8)
    static let green = Rgb(hex: 0x34D399)
    static let yellow = Rgb(hex: 0xFBBF24)
    static let orangeRed = Rgb(hex: 0xF9623E)
}

/// Colour of the gauge at `t`: 0 at the start (12 o'clock), 1 at the leading end (9 o'clock).
func gaugeColor(at t: CGFloat) -> Rgb {
    let clamped = min(max(t, 0), 1)
    if clamped <= 0.5 {
        return Design.green.mixed(with: Design.yellow, clamped * 2)
    }
    return Design.yellow.mixed(with: Design.orangeRed, (clamped - 0.5) * 2)
}

func makeGradient(_ colors: [CGColor], _ locations: [CGFloat], _ space: CGColorSpace) throws -> CGGradient {
    guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations) else {
        throw IconError("could not create a gradient")
    }
    return gradient
}

func fillDisc(_ context: CGContext, at centre: CGPoint, radius: CGFloat, color: CGColor) {
    context.setFillColor(color)
    context.fillEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
}

/// Draws the whole icon at `pixels` by `pixels` and returns it.
func renderIcon(pixels: Int) throws -> CGImage {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil, width: pixels, height: pixels,
              bitsPerComponent: 8, bytesPerRow: 0, space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else {
        throw IconError("could not create a \(pixels) px bitmap")
    }

    let scale = CGFloat(pixels) / Design.canvas
    func px(_ designValue: CGFloat) -> CGFloat {
        designValue * scale
    }

    // At 32 px and below the glow and the dot are dropped; the thicker stroke keeps the ring legible.
    let small = pixels <= 32
    let stroke = small ? Design.smallRingStroke : Design.ringStroke
    let ringRadius = (Design.ringOuterDiameter - stroke) / 2
    let centre = CGPoint(x: px(Design.canvas / 2), y: px(Design.canvas / 2))

    let inset = Design.tileInset
    let side = Design.canvas - 2 * inset
    let tile = CGPath(
        roundedRect: CGRect(x: px(inset), y: px(inset), width: px(side), height: px(side)),
        cornerWidth: px(Design.tileCornerRadius), cornerHeight: px(Design.tileCornerRadius),
        transform: nil
    )

    // The shadow is cast by an opaque fill; the gradient is then clipped to the same shape.
    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: px(Design.shadowOffsetY)),
        blur: px(Design.shadowBlur),
        color: CGColor(gray: 0, alpha: Design.shadowAlpha)
    )
    context.addPath(tile)
    context.setFillColor(Design.navy.color())
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tile)
    context.clip()
    let background = try makeGradient([Design.indigo.color(), Design.navy.color()], [0, 1], space)
    context.drawLinearGradient(
        background,
        start: CGPoint(x: px(inset), y: px(Design.canvas - inset)),
        end: CGPoint(x: px(Design.canvas - inset), y: px(inset)),
        options: []
    )
    if !small {
        let glow = try makeGradient(
            [Design.glow.color(alpha: Design.glowAlpha), Design.glow.color(alpha: 0)], [0, 1], space
        )
        context.drawRadialGradient(
            glow, startCenter: centre, startRadius: 0,
            endCenter: centre, endRadius: px(Design.glowRadius), options: []
        )
    }
    context.restoreGState()

    // The track is a closed ellipse so its stroke has no seam at 3 o'clock.
    context.setStrokeColor(CGColor(gray: 1, alpha: Design.trackAlpha))
    context.setLineWidth(px(stroke))
    context.addEllipse(in: CGRect(
        x: centre.x - px(ringRadius), y: centre.y - px(ringRadius),
        width: 2 * px(ringRadius), height: 2 * px(ringRadius)
    ))
    context.strokePath()

    // Round caps go under the arc. Each disc then shows only beyond its end, where it has
    // the end colour, and the arc covers the rest: no outline of the disc can show on the arc.
    let capRadius = px(stroke / 2)
    let startCap = CGPoint(x: centre.x, y: centre.y + px(ringRadius))
    let leadingCap = CGPoint(x: centre.x - px(ringRadius), y: centre.y)
    fillDisc(context, at: startCap, radius: capRadius, color: gaugeColor(at: 0).color())
    fillDisc(context, at: leadingCap, radius: capRadius, color: gaugeColor(at: 1).color())

    // CoreGraphics measures angles counter-clockwise from 3 o'clock, so 12 o'clock is pi/2
    // and a clockwise sweep decreases the angle. Each segment starts a fresh path.
    context.setLineCap(.butt)
    context.setLineWidth(px(stroke))
    for index in 0..<Design.arcSegments {
        let from = CGFloat(index) / CGFloat(Design.arcSegments)
        let to = min(1, CGFloat(index + 1) / CGFloat(Design.arcSegments) + Design.segmentOverlap)
        context.setStrokeColor(gaugeColor(at: (from + to) / 2).color())
        context.addArc(
            center: centre, radius: px(ringRadius),
            startAngle: .pi / 2 - from * Design.arcSweep,
            endAngle: .pi / 2 - to * Design.arcSweep,
            clockwise: true
        )
        context.strokePath()
    }

    // The white dot sits on the leading end, over the arc and its cap.
    if !small {
        fillDisc(context, at: leadingCap, radius: px(Design.dotDiameter / 2), color: CGColor(gray: 1, alpha: 1))
    }

    guard let image = context.makeImage() else {
        throw IconError("could not finish the \(pixels) px image")
    }
    return image
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else {
        throw IconError("could not open \(url.lastPathComponent) for writing")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw IconError("could not write \(url.lastPathComponent)")
    }
}

/// The members of an .iconset folder and the pixel size each one holds.
let iconsetMembers: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

func run(arguments: [String]) throws {
    guard arguments.count == 2 || arguments.count == 3 else {
        throw IconError("usage: swift Scripts/make-icon.swift <out.icns> [<preview.png>]")
    }
    let output = URL(fileURLWithPath: arguments[1])
    let fileManager = FileManager.default
    let work = fileManager.temporaryDirectory
        .appendingPathComponent("cupo-icon-\(UUID().uuidString)", isDirectory: true)
    let iconset = work.appendingPathComponent("AppIcon.iconset", isDirectory: true)
    try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: work) }

    print("Rendering the icon at 16 to 1024 pixels.")
    var renders: [Int: CGImage] = [:]
    for size in Set(iconsetMembers.map { $0.pixels }).sorted() {
        renders[size] = try renderIcon(pixels: size)
    }
    for member in iconsetMembers {
        guard let image = renders[member.pixels] else {
            throw IconError("no render for \(member.name)")
        }
        try writePNG(image, to: iconset.appendingPathComponent(member.name))
    }
    if arguments.count == 3 {
        guard let preview = renders[1024] else { throw IconError("no 1024 px render") }
        try writePNG(preview, to: URL(fileURLWithPath: arguments[2]))
        print("Kept the 1024 px preview at \(arguments[2]).")
    }

    print("Packing \(output.lastPathComponent) with iconutil.")
    try fileManager.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    let packer = Process()
    packer.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    packer.arguments = ["-c", "icns", "-o", output.path, iconset.path]
    try packer.run()
    packer.waitUntilExit()
    guard packer.terminationStatus == 0 else {
        throw IconError("iconutil failed with status \(packer.terminationStatus)")
    }
    print("Wrote \(output.path).")
}

do {
    try run(arguments: CommandLine.arguments)
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
