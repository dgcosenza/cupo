import CoreGraphics
import SwiftUI
import CupoCore

/// A vendor’s mark as a vector: the outline of the official artwork, normalized to its bounding box, so any frame
/// draws the mark undistorted.
struct AgentMarkShape: Shape {
    let mark: AgentMark

    /// The mark’s width for a given height, from the artwork’s proportions.
    static func width(for mark: AgentMark, height: CGFloat) -> CGFloat {
        let bounds = artworkBounds(of: mark)
        return height * bounds.width / bounds.height
    }

    func path(in rect: CGRect) -> Path {
        let bounds = Self.artworkBounds(of: mark)
        var transform = CGAffineTransform(
            a: rect.width / bounds.width,
            b: 0,
            c: 0,
            d: rect.height / bounds.height,
            tx: rect.minX - bounds.minX * rect.width / bounds.width,
            ty: rect.minY - bounds.minY * rect.height / bounds.height
        )
        guard let mapped = Self.artwork(of: mark).copy(using: &transform) else { return Path() }
        return Path(mapped)
    }

    /// The bounding box of each mark’s artwork. xAI’s Grok mark is drawn in 400 × 400; Meta Muse’s
    /// infinity-and-spark emblem uses its exact path bounds so any frame draws it undistorted.
    private static func artworkBounds(of mark: AgentMark) -> CGRect {
        switch mark {
        case .xAI:
            return CGRect(x: 56, y: 56, width: 400, height: 400)
        case .metaMuse:
            return metaMuseBounds
        }
    }

    private static let metaMusePath: CGPath = {
        let path = CGMutablePath()
        for shape in metaMuseShapes {
            path.addPath(CGPath.svg(shape))
        }
        return path
    }()

    private static let metaMuseBounds: CGRect = metaMusePath.boundingBoxOfPath

    /// The outline of each mark, in the artwork’s own coordinates: the artwork as its vendor publishes it.
    private static func artwork(of mark: AgentMark) -> CGPath {
        switch mark {
        case .xAI:
            let path = CGMutablePath()
            for shape in grokShapes {
                path.addPath(CGPath.svg(shape))
            }
            return path
        case .metaMuse:
            return metaMusePath
        }
    }

    /// Meta Muse Code emblem: a crisp 4-point Muse spark centered above Meta's continuous infinity ribbon
    /// (outer contour clockwise, inner cutouts counter-clockwise for non-zero fill parity on SwiftUI and SVG).
    private static let metaMuseShapes = [
        "M50 8C51.4 16 54 19.6 61 21C54 22.4 51.4 26 50 34C48.6 26 46 22.4 39 21C46 19.6 48.6 16 50 8Z",
        "M50 50C57 41 64 38 73 38C85.5 38 94 48.5 94 62C94 75.5 85.5 86 73 86C63 86 56.5 81 50 72C43.5 81 37 86 27 86C14.5 86 6 75.5 6 62C6 48.5 14.5 38 27 38C36 38 43 41 50 50Z",
        "M41 62C36.5 54 32.5 49 27 49C20.5 49 17 54.8 17 62C17 69.2 20.5 75 27 75C32.5 75 36.5 70 41 62Z",
        "M59 62C63.5 70 67.5 75 73 75C79.5 75 83 69.2 83 62C83 54.8 79.5 49 73 49C67.5 49 63.5 54 59 62Z",
    ]

    /// The two shapes of the Grok mark, exactly as grok.com publishes them. Together they draw the G crossed by
    /// the slash.
    private static let grokShapes = [
        "M210.484 312.759L343.465 210.383C349.984 205.364 359.302 207.322 362.408 215.117C378.758 256.231 371.454 305.64 338.925 339.563C306.397 373.487 261.137 380.927 219.768 363.983L174.577 385.803C239.394 432.008 318.104 420.581 367.289 369.251C406.303 328.564 418.386 273.104 407.088 223.091L407.19 223.198C390.807 149.726 411.218 120.359 453.03 60.3072C454.02 58.8833 455.01 57.4595 456 56L400.978 113.382V113.204L210.45 312.794",
        "M183.042 337.641C136.519 291.294 144.54 219.567 184.236 178.203C213.59 147.59 261.683 135.096 303.666 153.464L348.755 131.75C340.632 125.627 330.221 119.042 318.275 114.414C264.277 91.2407 199.63 102.774 155.735 148.516C113.513 192.549 100.236 260.254 123.036 318.027C140.069 361.206 112.148 391.748 84.0229 422.575C74.0561 433.503 64.0553 444.431 56 456L183.007 337.677",
    ]
}
