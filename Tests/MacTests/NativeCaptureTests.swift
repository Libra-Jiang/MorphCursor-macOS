import AppKit
import MorphCursorCore
import MorphCursorRendering
import Testing
@testable import MorphCursorMac

@Suite("Offline native cursor capture")
@MainActor
struct NativeCaptureTests {
    @Test func capturesNativeImagesWithRendererPixelsAndLogicalHotspots() throws {
        let destination = try fixtureDirectory()
        let assets = NativeCursorAssets()
        var manifest: [String] = []
        for preset in CursorPreset.allCases {
            var settings = PresetCatalog.create(preset)
            settings.linkStyle = .hand
            for state: CursorState in [.arrow, .link, .move, .text, .resizeHorizontal, .crosshair] {
                let scenario = "\(preset.rawValue)-\(state.rawValue)"
                let bitmap = try #require(SharedCursorBitmapRenderer.render(settings: settings, state: state))
                let cursor = try #require(assets.cursor(settings: settings, state: state))
                let source = try #require(cursor.image.cgImage(forProposedRect: nil, context: nil, hints: nil))
                #expect(cursor.image.size == NSSize(width: bitmap.pointWidth, height: bitmap.pointHeight))
                #expect(cursor.hotSpot == NSPoint(x: bitmap.hotspotX, y: bitmap.hotspotY))
                #expect(cursor.hotSpot.x >= 0 && cursor.hotSpot.x < cursor.image.size.width)
                #expect(cursor.hotSpot.y >= 0 && cursor.hotSpot.y < cursor.image.size.height)
                let representations = cursor.image.representations.compactMap { $0 as? NSBitmapImageRep }
                try #require(representations.count == 2)
                try #require(representations.map(\.pixelsWide).sorted() == [bitmap.pixelWidth / 2, bitmap.pixelWidth])
                try #require(representations.map(\.pixelsHigh).sorted() == [bitmap.pixelHeight / 2, bitmap.pixelHeight])
                let selected = try topRowRGBA(source)
                var matched = false
                for representation in representations {
                    let image = try #require(representation.cgImage)
                    let pixels = try topRowRGBA(image)
                    if image.width == source.width && image.height == source.height && pixels == selected {
                        matched = true
                    }
                    let scale = image.width == bitmap.pixelWidth ? 2 : 1
                    let name = "\(scenario)-\(scale)x"
                    try validate(image, pixels: pixels, bitmap: bitmap, scenario: name)
                    if let destination {
                        let filename = "\(name).rgba"
                        try Data(pixels).write(to: destination.appendingPathComponent(filename), options: .atomic)
                        manifest.append([filename, String(image.width), String(image.height),
                            String(Double(cursor.image.size.width)), String(Double(cursor.image.size.height)),
                            String(Double(cursor.hotSpot.x)), String(Double(cursor.hotSpot.y))].joined(separator: "\t"))
                    }
                }
                #expect(matched, "Default native image should match an exported representation: \(scenario)")
            }
        }
        if let destination {
            try Data((manifest.joined(separator: "\n") + "\n").utf8)
                .write(to: destination.appendingPathComponent("manifest.tsv"), options: .atomic)
        }
    }

    private func validate(
        _ source: CGImage, pixels captured: [UInt8], bitmap: SharedCursorBitmap, scenario: String
    ) throws {
        try #require(source.width == bitmap.pixelWidth || source.width * 2 == bitmap.pixelWidth)
        let sampleSide = bitmap.pixelWidth / source.width
        try #require(source.height * sampleSide == bitmap.pixelHeight)
        let expected = [UInt8](bitmap.premultipliedRGBA)
        var maximumError = 0
        var visiblePixels = 0
        var transparentPixels = 0
        var validPremultiplication = true
        for row in 0..<source.height {
            for column in 0..<source.width {
                let offset = (row * source.width + column) * 4
                let alpha = captured[offset + 3]
                visiblePixels += alpha >= 16 ? 1 : 0
                transparentPixels += alpha == 0 ? 1 : 0
                for channel in 0..<4 {
                    var total = 0
                    for sampleRow in 0..<sampleSide {
                        for sampleColumn in 0..<sampleSide {
                            let sourceRow = row * sampleSide + sampleRow
                            let sourceColumn = column * sampleSide + sampleColumn
                            total += Int(expected[(sourceRow * bitmap.pixelWidth + sourceColumn) * 4 + channel])
                        }
                    }
                    let sampleCount = sampleSide * sampleSide
                    let reference = (total + sampleCount / 2) / sampleCount
                    maximumError = max(maximumError, abs(Int(captured[offset + channel]) - reference))
                    if channel < 3 && captured[offset + channel] > alpha { validPremultiplication = false }
                }
            }
        }
        #expect(maximumError <= 1, "Pixel colors and direction: \(scenario)")
        #expect(visiblePixels >= 4 && transparentPixels > 0, "Effective alpha: \(scenario)")
        #expect(validPremultiplication, "Premultiplied RGBA: \(scenario)")
    }

    private func topRowRGBA(_ source: CGImage) throws -> [UInt8] {
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: source.width, height: source.height, bitsPerComponent: 8,
            bytesPerRow: source.width * 4, space: colorSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: pixels, count: source.width * source.height * 4))
    }

    private func fixtureDirectory() throws -> URL? {
        guard let path = ProcessInfo.processInfo.environment["MORPH_NATIVE_FIXTURES"] else { return nil }
        var isDirectory: ObjCBool = false
        try #require(path.hasPrefix("/"))
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        try #require(exists && isDirectory.boolValue)
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}
