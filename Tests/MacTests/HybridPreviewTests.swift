import AppKit
import MorphCursorCore
import MorphCursorRendering
import Testing
@testable import MorphCursorMac

@MainActor
@Test func rendersHybridLayers() throws {
    let assets = NativeCursorAssets()
    let width = 230
    let height = 176
    let anchor = CGPoint(x: 110, y: 84)
    let size = CGSize(width: width, height: height)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    func context(columns: Int) throws -> CGContext {
        let context = try #require(CGContext(
            data: nil, width: width * columns * 2, height: height * 2,
            bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.scaleBy(x: 2, y: 2)
        return context
    }
    let row = try context(columns: 4)
    var settings = PresetCatalog.create(.vibeMinimal)
    settings.cursorSize = 1.6
    settings.linkStyle = .hand
    settings.velocityStretchStrength = 0.8
    for (index, label) in ["静止", "链接", "移动与点击", "摇晃寻找"].enumerated() {
        let surface = CursorSurface(settings: settings)
        let state: CursorState = index == 1 ? .link : .arrow
        let cursor = try #require(assets.cursor(settings: settings, state: state))
        let bitmap = try #require(cursor.image.representations.compactMap {
            $0 as? NSBitmapImageRep
        }.max { $0.pixelsWide < $1.pixelsWide }?.cgImage)
        surface.resetNativeFrame(state: state)
        for frame in 0..<15 {
            if index == 3 {
                surface.setFinder(FinderFrame(
                    scale: 2.2, jelly: JellyPose(), active: true, emitStars: true,
                    starOpacity: 1, travel: SIMD2(-30, 5)
                ))
            }
            surface.updateCursor(
                at: anchor, state: state, leftPressed: index == 2 && frame > 4,
                rightPressed: false, deltaSeconds: 1.0 / 60,
                velocity: index == 2 ? SIMD2(1800, -700) : .zero,
                framesPerSecond: 60, updateMilliseconds: 0
            )
        }
        let effects = try context(columns: 1)
        effects.clear(CGRect(origin: .zero, size: size))
        surface.renderHybridEffects(in: effects, canvasSize: size)
        let overlay = try #require(effects.makeImage())
        let data = try #require(overlay.dataProvider?.data)
        let bytes = try #require(CFDataGetBytePtr(data))
        let pixels = (0..<overlay.height).reduce(0) { total, line in
            total + (0..<overlay.width).filter { column in
                bytes[line * overlay.bytesPerRow + column * 4 + 3] > 0
            }.count
        }
        if index < 2 {
            #expect(pixels == 0)
        } else {
            #expect(pixels > 0)
        }
        row.saveGState()
        row.translateBy(x: CGFloat(width * index), y: 0)
        let bounds = CGRect(origin: .zero, size: size)
        row.setFillColor(NSColor(calibratedWhite: index.isMultiple(of: 2) ? 0.98 : 0.94, alpha: 1).cgColor)
        row.fill(bounds)
        row.draw(overlay, in: bounds)
        row.draw(bitmap, in: CGRect(
            x: anchor.x - cursor.hotSpot.x,
            y: size.height - anchor.y - cursor.image.size.height + cursor.hotSpot.y,
            width: cursor.image.size.width, height: cursor.image.size.height
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: row, flipped: false)
        let title = NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 0.25, alpha: 1)
        ])
        title.draw(at: CGPoint(x: (size.width - title.size().width) / 2, y: 12))
        NSGraphicsContext.restoreGraphicsState()
        row.restoreGState()
    }
    if let path = ProcessInfo.processInfo.environment["MORPH_HYBRID_PREVIEW"] {
        let output = NSBitmapImageRep(cgImage: try #require(row.makeImage()))
        let png = try #require(output.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
