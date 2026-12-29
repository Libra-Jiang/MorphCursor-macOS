import AppKit
import MorphCursorCore
import MorphCursorRendering

@MainActor
final class NativeCursorAssets {
    private static let cacheLimit = 8
    private static let maximumPointSide: CGFloat = 128
    private static let minimumVisibleAlpha: UInt8 = 16
    private var cachedSettings: CursorSettings?
    private var cachedCursors: [(state: CursorState, cursor: NSCursor?)] = []

    init() {}

    func cursor(settings: CursorSettings, state: CursorState) -> NSCursor? {
        if cachedSettings != settings {
            cachedSettings = settings
            cachedCursors.removeAll(keepingCapacity: true)
        }
        guard state != .unknown,
              [
                settings.followFrequency, settings.dampingRatio, settings.cursorSize,
                settings.strokeWidth, settings.transitionSpeed, settings.velocityStretchStrength,
                settings.inertiaSpeed, settings.releaseBounceEnergy, settings.clickPulseDuration,
                settings.clickPulseSize, settings.glowStrength
              ].allSatisfy({ $0.isFinite }) else {
            return nil
        }
        if let cached = cachedCursors.first(where: { $0.state == state }) {
            return cached.cursor
        }
        let cursor = SharedCursorBitmapRenderer.render(settings: settings, state: state).flatMap { bitmap in
            Self.makeCursor(
                pixelWidth: bitmap.pixelWidth,
                pixelHeight: bitmap.pixelHeight,
                pointSize: NSSize(width: bitmap.pointWidth, height: bitmap.pointHeight),
                hotspot: NSPoint(x: bitmap.hotspotX, y: bitmap.hotspotY),
                premultipliedRGBA: bitmap.premultipliedRGBA
            )
        }
        if cachedCursors.count >= Self.cacheLimit {
            cachedCursors.removeFirst()
        }
        cachedCursors.append((state: state, cursor: cursor))
        return cursor
    }

    static func makeCursor(
        pixelWidth: Int,
        pixelHeight: Int,
        pointSize: NSSize,
        hotspot: NSPoint,
        premultipliedRGBA: Data
    ) -> NSCursor? {
        guard pointSize.width.isFinite, pointSize.height.isFinite,
              pointSize.width >= 1, pointSize.height >= 1,
              pointSize.width <= maximumPointSide, pointSize.height <= maximumPointSide,
              pointSize.width.rounded(.down) == pointSize.width,
              pointSize.height.rounded(.down) == pointSize.height,
              pixelWidth > 0, pixelHeight > 0,
              pixelWidth <= Int(maximumPointSide) * 2,
              pixelHeight <= Int(maximumPointSide) * 2,
              CGFloat(pixelWidth) == pointSize.width * 2,
              CGFloat(pixelHeight) == pointSize.height * 2,
              hotspot.x.isFinite, hotspot.y.isFinite,
              hotspot.x >= 0, hotspot.y >= 0,
              hotspot.x < pointSize.width, hotspot.y < pointSize.height,
              premultipliedRGBA.count == pixelWidth * pixelHeight * 4 else {
            return nil
        }

        let retinaPixels = [UInt8](premultipliedRGBA)
        var visiblePixelCount = 0
        for offset in stride(from: 0, to: retinaPixels.count, by: 4) {
            let alpha = retinaPixels[offset + 3]
            guard retinaPixels[offset] <= alpha,
                  retinaPixels[offset + 1] <= alpha,
                  retinaPixels[offset + 2] <= alpha else {
                return nil
            }
            if alpha >= minimumVisibleAlpha {
                visiblePixelCount += 1
            }
        }
        guard visiblePixelCount >= 4 else {
            return nil
        }

        let standardWidth = pixelWidth / 2
        let standardHeight = pixelHeight / 2
        var standardPixels = [UInt8](repeating: 0, count: standardWidth * standardHeight * 4)
        for row in 0..<standardHeight {
            for column in 0..<standardWidth {
                let topOffset = ((row * 2) * pixelWidth + column * 2) * 4
                let bottomOffset = topOffset + pixelWidth * 4
                let destinationOffset = (row * standardWidth + column) * 4
                for channel in 0..<4 {
                    let total = Int(retinaPixels[topOffset + channel])
                        + Int(retinaPixels[topOffset + 4 + channel])
                        + Int(retinaPixels[bottomOffset + channel])
                        + Int(retinaPixels[bottomOffset + 4 + channel])
                    standardPixels[destinationOffset + channel] = UInt8((total + 2) / 4)
                }
            }
        }
        guard stride(from: 3, to: standardPixels.count, by: 4).contains(where: {
            standardPixels[$0] >= minimumVisibleAlpha
        }),
        let standardRepresentation = representation(
            pixels: Data(standardPixels), width: standardWidth, height: standardHeight, pointSize: pointSize
        ),
        let retinaRepresentation = representation(
            pixels: premultipliedRGBA, width: pixelWidth, height: pixelHeight, pointSize: pointSize
        ) else {
            return nil
        }
        let image = NSImage(size: pointSize)
        image.addRepresentation(standardRepresentation)
        image.addRepresentation(retinaRepresentation)
        return NSCursor(image: image, hotSpot: hotspot)
    }

    private static func representation(
        pixels: Data,
        width: Int,
        height: Int,
        pointSize: NSSize
    ) -> NSBitmapImageRep? {
        guard let provider = CGDataProvider(data: pixels as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Big.rawValue
                    | CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            return nil
        }
        let representation = NSBitmapImageRep(cgImage: image)
        representation.size = pointSize
        return representation
    }
}
