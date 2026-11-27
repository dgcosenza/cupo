import CoreGraphics

extension CGPath {
    /// Reads SVG path data into a path: the moveto, lineto, horizontal, vertical, cubic and quadratic curve
    /// commands, absolute or relative, with implicit repetition, closed by Z. Vendor marks are published as artwork
    /// in this form, and reading it directly keeps the drawing identical to what the vendor publishes.
    static func svg(_ data: String) -> CGPath {
        let path = CGMutablePath()
        var tokens: [String] = []
        var number = ""
        for character in data {
            if character.isNumber || character == "." || character == "-" || character == "+" {
                number.append(character)
            } else {
                if !number.isEmpty {
                    tokens.append(number)
                    number = ""
                }
                if character.isLetter {
                    tokens.append(String(character))
                }
            }
        }
        if !number.isEmpty { tokens.append(number) }

        var index = 0
        var command = ""
        var current = CGPoint.zero
        var start = CGPoint.zero
        var lastControl: CGPoint?

        func value() -> CGFloat? {
            guard index < tokens.count, let number = Double(tokens[index]) else { return nil }
            index += 1
            return CGFloat(number)
        }
        func point(_ x: CGFloat, _ y: CGFloat, relative: Bool) -> CGPoint {
            relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
        }

        while index < tokens.count {
            if let first = tokens[index].first, first.isLetter {
                command = tokens[index]
                index += 1
                if command == "Z" || command == "z" {
                    path.closeSubpath()
                    current = start
                    lastControl = nil
                    continue
                }
            }
            guard let upper = command.uppercased().first else {
                index += 1
                continue
            }
            let relative = command.first?.isLowercase == true
            switch upper {
            case "M":
                guard let x = value(), let y = value() else { index = tokens.count; continue }
                let moved = point(x, y, relative: relative)
                path.move(to: moved)
                current = moved
                start = moved
                // Later pairs of a moveto are linetos, as SVG reads them.
                command = relative ? "l" : "L"
                lastControl = nil
            case "L":
                guard let x = value(), let y = value() else { index = tokens.count; continue }
                let lined = point(x, y, relative: relative)
                path.addLine(to: lined)
                current = lined
                lastControl = nil
            case "H":
                guard let x = value() else { index = tokens.count; continue }
                let lined = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: lined)
                current = lined
                lastControl = nil
            case "V":
                guard let y = value() else { index = tokens.count; continue }
                let lined = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: lined)
                current = lined
                lastControl = nil
            case "C":
                guard let x1 = value(), let y1 = value(), let x2 = value(), let y2 = value(),
                      let x = value(), let y = value() else { index = tokens.count; continue }
                let control1 = point(x1, y1, relative: relative)
                let control2 = point(x2, y2, relative: relative)
                let end = point(x, y, relative: relative)
                path.addCurve(to: end, control1: control1, control2: control2)
                current = end
                lastControl = control2
            case "S":
                guard let x2 = value(), let y2 = value(), let x = value(), let y = value() else { index = tokens.count; continue }
                // A smooth curve reflects the previous curve's last control point.
                let control1 = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                let control2 = point(x2, y2, relative: relative)
                let end = point(x, y, relative: relative)
                path.addCurve(to: end, control1: control1, control2: control2)
                current = end
                lastControl = control2
            case "Q":
                guard let x1 = value(), let y1 = value(), let x = value(), let y = value() else { index = tokens.count; continue }
                let control = point(x1, y1, relative: relative)
                let end = point(x, y, relative: relative)
                path.addQuadCurve(to: end, control: control)
                current = end
                lastControl = control
            case "T":
                guard let x = value(), let y = value() else { index = tokens.count; continue }
                let control = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                let end = point(x, y, relative: relative)
                path.addQuadCurve(to: end, control: control)
                current = end
                lastControl = control
            default:
                index += 1
            }
        }
        return path
    }
}
