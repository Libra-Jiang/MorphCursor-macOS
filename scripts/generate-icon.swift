import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("usage: generate-icon.swift <AppIcon.iconset>\n", stderr)
    exit(2)
}

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

func drawIcon(pixels: Int) -> Data {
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
        fatalError("Could not allocate icon bitmap")
    }

    let size = CGFloat(pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high

    let tile = NSRect(x: size * 0.055, y: size * 0.055, width: size * 0.89, height: size * 0.89)
    let tilePath = NSBezierPath(
        roundedRect: tile,
        xRadius: size * 0.225,
        yRadius: size * 0.225
    )
    let tileGradient = NSGradient(
        starting: NSColor(calibratedRed: 0.235, green: 0.325, blue: 0.295, alpha: 1),
        ending: NSColor(calibratedRed: 0.145, green: 0.225, blue: 0.205, alpha: 1)
    )
    tileGradient?.draw(in: tilePath, angle: -90)

    NSColor.white.withAlphaComponent(0.12).setStroke()
    tilePath.lineWidth = max(1, size * 0.012)
    tilePath.stroke()

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = size * 0.035
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.022)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()

    let pointer = NSBezierPath()
    pointer.move(to: NSPoint(x: size * 0.265, y: size * 0.735))
    pointer.line(to: NSPoint(x: size * 0.305, y: size * 0.300))
    pointer.line(to: NSPoint(x: size * 0.445, y: size * 0.430))
    pointer.line(to: NSPoint(x: size * 0.545, y: size * 0.255))
    pointer.line(to: NSPoint(x: size * 0.635, y: size * 0.305))
    pointer.line(to: NSPoint(x: size * 0.535, y: size * 0.480))
    pointer.line(to: NSPoint(x: size * 0.745, y: size * 0.485))
    pointer.close()
    NSColor(calibratedRed: 0.992, green: 0.968, blue: 0.914, alpha: 1).setFill()
    pointer.fill()

    let foldedEdge = NSBezierPath()
    foldedEdge.move(to: NSPoint(x: size * 0.305, y: size * 0.300))
    foldedEdge.line(to: NSPoint(x: size * 0.445, y: size * 0.430))
    foldedEdge.line(to: NSPoint(x: size * 0.545, y: size * 0.255))
    foldedEdge.line(to: NSPoint(x: size * 0.635, y: size * 0.305))
    foldedEdge.line(to: NSPoint(x: size * 0.535, y: size * 0.480))
    NSColor(calibratedRed: 0.66, green: 0.76, blue: 0.70, alpha: 0.72).setStroke()
    foldedEdge.lineWidth = max(1, size * 0.025)
    foldedEdge.lineJoinStyle = .round
    foldedEdge.stroke()
    NSGraphicsContext.restoreGraphicsState()

    let dotRect = NSRect(
        x: size * 0.655,
        y: size * 0.690,
        width: size * 0.165,
        height: size * 0.165
    )
    let dot = NSBezierPath(ovalIn: dotRect)
    NSColor(calibratedRed: 0.918, green: 0.647, blue: 0.518, alpha: 1).setFill()
    dot.fill()
    NSColor.white.withAlphaComponent(0.28).setStroke()
    dot.lineWidth = max(0.5, size * 0.009)
    dot.stroke()

    NSGraphicsContext.current?.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("Could not encode icon PNG")
    }
    return data
}

try FileManager.default.createDirectory(
    at: outputDirectory,
    withIntermediateDirectories: true
)

for variant in variants {
    try drawIcon(pixels: variant.pixels).write(
        to: outputDirectory.appendingPathComponent(variant.name)
    )
}
