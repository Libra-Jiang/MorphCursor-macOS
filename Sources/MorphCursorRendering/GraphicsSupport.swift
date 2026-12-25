import CoreGraphics
import Foundation

struct RenderColor: Equatable, Sendable {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let alpha: CGFloat

    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init?(hex: String) {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "#" else {
            return nil
        }
        let digits = String(trimmed.dropFirst())
        guard digits.count == 6 || digits.count == 8,
              let value = UInt64(digits, radix: 16) else {
            return nil
        }

        if digits.count == 8 {
            alpha = CGFloat((value >> 24) & 0xFF) / 255
            red = CGFloat((value >> 16) & 0xFF) / 255
            green = CGFloat((value >> 8) & 0xFF) / 255
            blue = CGFloat(value & 0xFF) / 255
        } else {
            alpha = 1
            red = CGFloat((value >> 16) & 0xFF) / 255
            green = CGFloat((value >> 8) & 0xFF) / 255
            blue = CGFloat(value & 0xFF) / 255
        }
    }

    var cgColor: CGColor {
        let space = CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        return CGColor(
            colorSpace: space,
            components: [red, green, blue, alpha]
        ) ?? CGColor(gray: 1, alpha: alpha)
    }

    var opaque: RenderColor {
        RenderColor(red: red, green: green, blue: blue, alpha: 1)
    }

    func blended(with other: RenderColor, amount: CGFloat) -> RenderColor {
        let clamped = min(max(amount, 0), 1)
        return RenderColor(
            red: red + (other.red - red) * clamped,
            green: green + (other.green - green) * clamped,
            blue: blue + (other.blue - blue) * clamped,
            alpha: alpha + (other.alpha - alpha) * clamped
        )
    }

    func withAlpha(_ value: CGFloat) -> RenderColor {
        RenderColor(
            red: red,
            green: green,
            blue: blue,
            alpha: min(max(value, 0), 1)
        )
    }
}

enum RenderGeometry {
    static func polyline(_ points: [CGPoint], closed: Bool) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else {
            return path
        }
        path.move(to: first)
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        if closed {
            path.closeSubpath()
        }
        return path
    }

    static func samplePolygon(_ points: [CGPoint], at amount: Double) -> CGPoint {
        guard !points.isEmpty else {
            return .zero
        }
        let lengths = points.indices.map { index -> Double in
            let next = points[(index + 1) % points.count]
            return Double(hypot(
                next.x - points[index].x,
                next.y - points[index].y
            ))
        }
        let perimeter = lengths.reduce(0, +)
        var target = min(max(amount, 0), 0.999999) * perimeter
        for index in points.indices {
            if target <= lengths[index] {
                let next = points[(index + 1) % points.count]
                let fraction = lengths[index] <= 0 ? 0 : target / lengths[index]
                return CGPoint(
                    x: points[index].x + (next.x - points[index].x) * fraction,
                    y: points[index].y + (next.y - points[index].y) * fraction
                )
            }
            target -= lengths[index]
        }
        return points[0]
    }

    static func starPath() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -1))
        path.addQuadCurve(
            to: CGPoint(x: 0.32, y: -0.36),
            control: CGPoint(x: 0.10, y: -1)
        )
        path.addLine(to: CGPoint(x: 0.91, y: -0.29))
        path.addQuadCurve(
            to: CGPoint(x: 0.92, y: -0.11),
            control: CGPoint(x: 1.05, y: -0.25)
        )
        path.addLine(to: CGPoint(x: 0.49, y: 0.29))
        path.addLine(to: CGPoint(x: 0.60, y: 0.86))
        path.addQuadCurve(
            to: CGPoint(x: 0.45, y: 0.92),
            control: CGPoint(x: 0.61, y: 1)
        )
        path.addLine(to: CGPoint(x: 0, y: 0.65))
        path.addLine(to: CGPoint(x: -0.45, y: 0.92))
        path.addQuadCurve(
            to: CGPoint(x: -0.60, y: 0.86),
            control: CGPoint(x: -0.61, y: 1)
        )
        path.addLine(to: CGPoint(x: -0.49, y: 0.29))
        path.addLine(to: CGPoint(x: -0.92, y: -0.11))
        path.addQuadCurve(
            to: CGPoint(x: -0.91, y: -0.29),
            control: CGPoint(x: -1.05, y: -0.25)
        )
        path.addLine(to: CGPoint(x: -0.32, y: -0.36))
        path.addQuadCurve(
            to: CGPoint(x: 0, y: -1),
            control: CGPoint(x: -0.10, y: -1)
        )
        path.closeSubpath()
        return path
    }

    static func glintPath() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -1))
        path.addCurve(
            to: CGPoint(x: 0.85, y: 0),
            control1: CGPoint(x: 0.15, y: -0.26),
            control2: CGPoint(x: 0.18, y: -0.18)
        )
        path.addCurve(
            to: CGPoint(x: 0, y: 1),
            control1: CGPoint(x: 0.18, y: 0.18),
            control2: CGPoint(x: 0.15, y: 0.26)
        )
        path.addCurve(
            to: CGPoint(x: -0.85, y: 0),
            control1: CGPoint(x: -0.15, y: 0.26),
            control2: CGPoint(x: -0.18, y: 0.18)
        )
        path.addCurve(
            to: CGPoint(x: 0, y: -1),
            control1: CGPoint(x: -0.18, y: -0.18),
            control2: CGPoint(x: -0.15, y: -0.26)
        )
        path.closeSubpath()
        return path
    }

    static func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
        CGPath(
            roundedRect: rect,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
    }
}

extension CGContext {
    func withSavedState(_ body: () -> Void) {
        saveGState()
        body()
        restoreGState()
    }

    func scaleAbout(_ point: CGPoint, x: CGFloat, y: CGFloat) {
        translateBy(x: point.x, y: point.y)
        scaleBy(x: x, y: y)
        translateBy(x: -point.x, y: -point.y)
    }

    func rotate(radians: CGFloat, about point: CGPoint) {
        translateBy(x: point.x, y: point.y)
        rotate(by: radians)
        translateBy(x: -point.x, y: -point.y)
    }

    func fill(_ path: CGPath, color: RenderColor, alpha: CGFloat = 1) {
        withSavedState {
            if alpha < 0.999999 {
                setAlpha(alpha)
            }
            setFillColor(color.cgColor)
            addPath(path)
            fillPath(using: .winding)
        }
    }

    func stroke(
        _ path: CGPath,
        color: RenderColor,
        width: CGFloat,
        alpha: CGFloat = 1,
        cap: CGLineCap = .round,
        join: CGLineJoin = .round
    ) {
        withSavedState {
            if alpha < 0.999999 {
                setAlpha(alpha)
            }
            addPath(path)
            setStrokeColor(color.cgColor)
            setLineWidth(width)
            setLineCap(cap)
            setLineJoin(join)
            strokePath()
        }
    }

    func strokeGradient(
        _ path: CGPath,
        gradient: CGGradient,
        width: CGFloat,
        alpha: CGFloat,
        from start: CGPoint,
        to end: CGPoint
    ) {
        withSavedState {
            if alpha < 0.999999 {
                setAlpha(alpha)
            }
            addPath(path)
            setLineWidth(width)
            setLineCap(.round)
            setLineJoin(.round)
            replacePathWithStrokedPath()
            clip()
            drawLinearGradient(
                gradient,
                start: start,
                end: end,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
    }

    func fillGradient(
        _ path: CGPath,
        gradient: CGGradient,
        alpha: CGFloat,
        from start: CGPoint,
        to end: CGPoint
    ) {
        withSavedState {
            if alpha < 0.999999 {
                setAlpha(alpha)
            }
            addPath(path)
            clip(using: .winding)
            drawLinearGradient(
                gradient,
                start: start,
                end: end,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
    }
}

func lerp(_ from: CGPoint, _ to: CGPoint, _ amount: CGFloat) -> CGPoint {
    CGPoint(
        x: from.x + (to.x - from.x) * amount,
        y: from.y + (to.y - from.y) * amount
    )
}

func lerp(_ from: CGFloat, _ to: CGFloat, _ amount: CGFloat) -> CGFloat {
    from + (to - from) * amount
}

func smoothStep(_ value: CGFloat) -> CGFloat {
    let clamped = min(max(value, 0), 1)
    return clamped * clamped * (3 - 2 * clamped)
}
