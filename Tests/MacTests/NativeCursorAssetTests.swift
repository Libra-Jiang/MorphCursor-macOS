import AppKit
import MorphCursorCore
import MorphCursorRendering
import Testing
@testable import MorphCursorMac

@Suite("Native cursor assets")
@MainActor
struct NativeCursorAssetTests {
    @Test func producesStaticCursorsForKnownStates() throws {
        let assets = NativeCursorAssets()
        let settings = CursorSettings()
        for state in CursorState.allCases where state != .unknown {
            let bitmap = try #require(SharedCursorBitmapRenderer.render(settings: settings, state: state))
            let cursor = try #require(assets.cursor(settings: settings, state: state))
            #expect(cursor.hotSpot == NSPoint(x: bitmap.hotspotX, y: bitmap.hotspotY))
            #expect(cursor.image.size == NSSize(width: bitmap.pointWidth, height: bitmap.pointHeight))
            let representations = cursor.image.representations.compactMap { $0 as? NSBitmapImageRep }
            #expect(representations.count == 2)
            for scale in [1, 2] {
                let representation = try #require(representations.first {
                    $0.pixelsWide == Int(bitmap.pointWidth) * scale
                        && $0.pixelsHigh == Int(bitmap.pointHeight) * scale
                })
                #expect(representation.size == cursor.image.size)
                #expect(representation.hasAlpha)
                #expect(representation.samplesPerPixel == 4)
            }
        }
        #expect(assets.cursor(settings: settings, state: .unknown) == nil)
    }

    @Test func preservesTopRowsPremultipliedColorsAndLogicalHotspot() throws {
        let fixture = NativeCursorBitmapFixture()
        let cursor = try #require(fixture.makeCursor())
        #expect(cursor.hotSpot == fixture.hotspot)
        #expect(cursor.image.size == fixture.pointSize)
        for scale in [1, 2] {
            let representation = try #require(cursor.image.representations.compactMap {
                $0 as? NSBitmapImageRep
            }.first { $0.pixelsWide == scale * 2 && $0.pixelsHigh == scale * 2 })
            let source = try #require(representation.cgImage)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try #require(CGContext(
                data: nil, width: source.width, height: source.height,
                bitsPerComponent: 8, bytesPerRow: source.width * 4, space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setBlendMode(.copy)
            context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
            let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            for row in 0..<source.height {
                for column in 0..<source.width {
                    let offset = (row * source.width + column) * 4
                    let expected = ((row * 2 / scale) * 4 + (column * 2 / scale)) * 4
                    for channel in 0..<4 {
                        let original = fixture.premultipliedRGBA[expected + channel]
                        #expect(abs(Int(pixels[offset + channel]) - Int(original)) <= 1)
                    }
                }
            }
        }
    }

    @Test func averagesPremultipliedChannelsForStandardResolution() throws {
        var fixture = NativeCursorBitmapFixture()
        fixture.premultipliedRGBA.replaceSubrange(0..<4, with: [0, 0, 0, 0])
        let cursor = try #require(fixture.makeCursor())
        let representation = try #require(cursor.image.representations.compactMap {
            $0 as? NSBitmapImageRep
        }.first { $0.pixelsWide == 2 })
        let topLeft = try #require(representation.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB))
        #expect(abs(topLeft.redComponent - 1) < 0.01)
        #expect(abs(topLeft.alphaComponent - 96.0 / 255.0) < 0.01)
    }

    @Test func reusesCursorsAndInvalidatesEverySettingsChange() throws {
        let assets = NativeCursorAssets()
        var settings = CursorSettings()
        let original = try #require(assets.cursor(settings: settings, state: .arrow))
        let repeated = try #require(assets.cursor(settings: settings, state: .arrow))
        #expect(original === repeated)
        settings.accentColor = "#FF2040"
        let recolored = try #require(assets.cursor(settings: settings, state: .arrow))
        #expect(recolored !== original)
        settings.refreshRate = 60
        let refreshed = try #require(assets.cursor(settings: settings, state: .arrow))
        #expect(refreshed !== recolored)
        #expect(assets.cursor(settings: CursorSettings(), state: .unknown) == nil)
        let restored = try #require(assets.cursor(settings: settings, state: .arrow))
        #expect(restored !== refreshed)
    }

    @Test func evictsOldStatesFromBoundedCache() throws {
        let assets = NativeCursorAssets()
        let settings = CursorSettings()
        let original = try #require(assets.cursor(settings: settings, state: .arrow))
        for state in CursorState.allCases where state != .unknown && state != .arrow {
            _ = try #require(assets.cursor(settings: settings, state: state))
        }
        let regenerated = try #require(assets.cursor(settings: settings, state: .arrow))
        #expect(regenerated !== original)
        let repeated = try #require(assets.cursor(settings: settings, state: .arrow))
        #expect(repeated === regenerated)
    }

    @Test(arguments: [0, -2, 258, Int.max])
    func rejectsInvalidPixelDimensions(pixelSide: Int) {
        var fixture = NativeCursorBitmapFixture()
        fixture.pixelWidth = pixelSide
        #expect(fixture.makeCursor() == nil)
        fixture = NativeCursorBitmapFixture()
        fixture.pixelHeight = pixelSide
        #expect(fixture.makeCursor() == nil)
    }

    @Test(arguments: [Double.nan, Double.infinity, -Double.infinity, 0, -1, 129, 2.5])
    func rejectsInvalidLogicalDimensions(pointSide: Double) {
        var fixture = NativeCursorBitmapFixture()
        fixture.pointSize.width = pointSide
        #expect(fixture.makeCursor() == nil)
        fixture = NativeCursorBitmapFixture()
        fixture.pointSize.height = pointSide
        #expect(fixture.makeCursor() == nil)
    }

    @Test(arguments: [Double.nan, Double.infinity, -Double.infinity, -0.5, 2, 3])
    func rejectsOutOfBoundsHotspots(coordinate: Double) {
        var fixture = NativeCursorBitmapFixture()
        fixture.hotspot.x = coordinate
        #expect(fixture.makeCursor() == nil)
        fixture = NativeCursorBitmapFixture()
        fixture.hotspot.y = coordinate
        #expect(fixture.makeCursor() == nil)
    }

    @Test(arguments: [0, 63, 65])
    func rejectsMalformedPayloads(byteCount: Int) {
        var fixture = NativeCursorBitmapFixture()
        fixture.premultipliedRGBA = Data(repeating: 255, count: byteCount)
        #expect(fixture.makeCursor() == nil)
    }

    @Test(arguments: [UInt8(0), UInt8(1), UInt8(15)])
    func rejectsInvisibleAndNearlyInvisibleBitmaps(alpha: UInt8) {
        var fixture = NativeCursorBitmapFixture()
        fixture.premultipliedRGBA = Data(repeating: alpha, count: 64)
        #expect(fixture.makeCursor() == nil)
    }

    @Test func rejectsInsufficientVisibleAreaAndMalformedPremultiplication() {
        var fixture = NativeCursorBitmapFixture()
        fixture.premultipliedRGBA = Data(repeating: 0, count: 64)
        fixture.premultipliedRGBA.replaceSubrange(0..<4, with: [255, 255, 255, 255])
        #expect(fixture.makeCursor() == nil)
        fixture = NativeCursorBitmapFixture()
        fixture.premultipliedRGBA[0] = 255
        #expect(fixture.makeCursor() == nil)
    }

    @Test func rejectsNearInvisibleStandardResolution() {
        var fixture = NativeCursorBitmapFixture()
        fixture.premultipliedRGBA = Data(repeating: 0, count: 64)
        for offset in [0, 8, 32, 40] {
            fixture.premultipliedRGBA.replaceSubrange(offset..<(offset + 4), with: [16, 0, 0, 16])
        }
        #expect(fixture.makeCursor() == nil)
    }

    @Test func acceptsMaximumDimensionsAndFractionalHotspot() throws {
        var fixture = NativeCursorBitmapFixture()
        fixture.pixelWidth = 256
        fixture.pixelHeight = 256
        fixture.pointSize = NSSize(width: 128, height: 128)
        fixture.hotspot = NSPoint(x: 127.5, y: 127.5)
        fixture.premultipliedRGBA = Data(repeating: 255, count: 256 * 256 * 4)
        let cursor = try #require(fixture.makeCursor())
        #expect(cursor.image.size == fixture.pointSize)
        #expect(cursor.hotSpot == fixture.hotspot)
        #expect(cursor.image.representations.count == 2)
    }

    @Test func rejectsMismatchedRetinaDimensions() {
        var fixture = NativeCursorBitmapFixture()
        fixture.pixelWidth = 6
        fixture.premultipliedRGBA = Data(repeating: 255, count: 6 * 4 * 4)
        #expect(fixture.makeCursor() == nil)
        fixture = NativeCursorBitmapFixture()
        fixture.pixelHeight = 6
        fixture.premultipliedRGBA = Data(repeating: 255, count: 4 * 6 * 4)
        #expect(fixture.makeCursor() == nil)
    }

    @Test func preservesVisibleTranslucentSettings() throws {
        let assets = NativeCursorAssets()
        var settings = CursorSettings()
        settings.accentColor = "#8080FF20"
        settings.outlineColor = "#80000000"
        _ = try #require(assets.cursor(settings: settings, state: .arrow))
        settings.accentColor = "#0170F6D2"
        settings.outlineColor = "#010A0F14"
        #expect(assets.cursor(settings: settings, state: .arrow) == nil)
    }

    @Test(arguments: [Double.nan, Double.infinity, -Double.infinity])
    func rejectsNonfiniteSettings(value: Double) {
        let assets = NativeCursorAssets()
        var settings = CursorSettings()
        settings.cursorSize = value
        #expect(assets.cursor(settings: settings, state: .arrow) == nil)
        settings = CursorSettings()
        settings.strokeWidth = value
        #expect(assets.cursor(settings: settings, state: .arrow) == nil)
        settings = CursorSettings()
        settings.glowStrength = value
        #expect(assets.cursor(settings: settings, state: .arrow) == nil)
    }
}

private struct NativeCursorBitmapFixture {
    var pixelWidth = 4
    var pixelHeight = 4
    var pointSize = NSSize(width: 2, height: 2)
    var hotspot = NSPoint(x: 0.5, y: 1.5)
    var premultipliedRGBA = Data([
        128, 0, 0, 128, 128, 0, 0, 128, 0, 0, 0, 0, 0, 0, 0, 0,
        128, 0, 0, 128, 128, 0, 0, 128, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 255, 0, 255, 0, 255, 0, 255, 0, 0, 64, 64, 0, 0, 64, 64,
        0, 255, 0, 255, 0, 255, 0, 255, 0, 0, 64, 64, 0, 0, 64, 64
    ])

    @MainActor
    func makeCursor() -> NSCursor? {
        NativeCursorAssets.makeCursor(
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            pointSize: pointSize,
            hotspot: hotspot,
            premultipliedRGBA: premultipliedRGBA
        )
    }
}
