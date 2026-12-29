import CoreGraphics
import Foundation
import MorphCursorCore

public struct SharedCursorBitmap: Equatable, Sendable {
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let pointWidth: Double
    public let pointHeight: Double
    public let hotspotX: Double
    public let hotspotY: Double
    public let premultipliedRGBA: Data
}

public enum SharedCursorBitmapRenderer {
    public static let logicalCanvasSide: CGFloat = 320
    public static let outputScale = 2

    public static func render(
        settings: CursorSettings,
        state: CursorState
    ) -> SharedCursorBitmap? {
        var normalized = settings.normalize()
        normalized.showDiagnostics = false
        let surface = CursorSurface(settings: normalized)
        let renderedState: CursorState = state == .unknown ? .arrow : state
        surface.resetNativeFrame(state: renderedState)
        surface.updateCursor(
            at: CGPoint(x: logicalCanvasSide / 2, y: logicalCanvasSide / 2),
            state: renderedState,
            leftPressed: false,
            rightPressed: false,
            middlePressed: false,
            deltaSeconds: 1.0 / 60.0,
            velocity: .zero,
            framesPerSecond: 60,
            updateMilliseconds: 0
        )

        let pixelSide = Int(logicalCanvasSide) * outputScale
        let bytesPerRow = pixelSide * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * pixelSide)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: pixelSide,
                height: pixelSide,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return false
            }
            context.scaleBy(x: CGFloat(outputScale), y: CGFloat(outputScale))
            surface.render(
                in: context,
                canvasSize: CGSize(width: logicalCanvasSide, height: logicalCanvasSide)
            )
            return true
        }
        guard rendered else {
            return nil
        }

        var minX = pixelSide
        var minY = pixelSide
        var maxX = -1
        var maxY = -1
        for y in 0..<pixelSide {
            for x in 0..<pixelSide {
                if pixels[(y * pixelSide + x) * 4 + 3] > 0 {
                    minX = min(minX, x)
                    minY = min(minY, y)
                    maxX = max(maxX, x)
                    maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= minX, maxY >= minY else {
            return nil
        }

        let paddedMinX = max(0, minX - 2) & ~1
        let paddedMinY = max(0, minY - 2) & ~1
        let paddedMaxX = min(pixelSide, ((maxX + 3) & ~1))
        let paddedMaxY = min(pixelSide, ((maxY + 3) & ~1))
        let width = paddedMaxX - paddedMinX
        let height = paddedMaxY - paddedMinY
        guard width > 0, height > 0 else {
            return nil
        }

        var cropped = [UInt8]()
        cropped.reserveCapacity(width * height * 4)
        for y in paddedMinY..<paddedMaxY {
            let start = (y * pixelSide + paddedMinX) * 4
            cropped.append(contentsOf: pixels[start..<(start + width * 4)])
        }

        let centerPixel = Int(logicalCanvasSide) * outputScale / 2
        let hotspotX = Double(centerPixel - paddedMinX) / Double(outputScale)
        let hotspotY = Double(centerPixel - paddedMinY) / Double(outputScale)
        let pointWidth = Double(width) / Double(outputScale)
        let pointHeight = Double(height) / Double(outputScale)
        guard hotspotX >= 0, hotspotY >= 0,
              hotspotX <= pointWidth, hotspotY <= pointHeight else {
            return nil
        }
        return SharedCursorBitmap(
            pixelWidth: width,
            pixelHeight: height,
            pointWidth: pointWidth,
            pointHeight: pointHeight,
            hotspotX: hotspotX,
            hotspotY: hotspotY,
            premultipliedRGBA: Data(cropped)
        )
    }
}
