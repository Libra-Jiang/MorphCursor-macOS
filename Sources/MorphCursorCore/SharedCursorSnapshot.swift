import Foundation

public struct SharedCursorSnapshot: Equatable, Sendable {
    public static let magic = Data("MORPHCUR".utf8)
    public static let version: UInt32 = 1
    public static let headerByteCount = 68
    public static let maximumPixelSide = 1_024

    public let active: Bool
    public let captureDuringNativeFallback: Bool
    public let processIdentifier: Int32
    public let generatedAtMilliseconds: UInt64
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let pointWidth: Double
    public let pointHeight: Double
    public let hotspotX: Double
    public let hotspotY: Double
    public let premultipliedRGBA: Data

    public init?(
        active: Bool = true,
        captureDuringNativeFallback: Bool = false,
        processIdentifier: Int32,
        generatedAtMilliseconds: UInt64,
        pixelWidth: Int,
        pixelHeight: Int,
        pointWidth: Double,
        pointHeight: Double,
        hotspotX: Double,
        hotspotY: Double,
        rgba: Data
    ) {
        guard Self.magic.count == 8,
              processIdentifier > 1,
              (1...Self.maximumPixelSide).contains(pixelWidth),
              (1...Self.maximumPixelSide).contains(pixelHeight),
              pointWidth.isFinite, pointHeight.isFinite,
              pointWidth > 0, pointHeight > 0,
              pointWidth <= 512, pointHeight <= 512,
              hotspotX.isFinite, hotspotY.isFinite,
              hotspotX >= 0, hotspotY >= 0,
              hotspotX <= pointWidth, hotspotY <= pointHeight,
              rgba.count == pixelWidth * pixelHeight * 4 else {
            return nil
        }
        self.active = active
        self.captureDuringNativeFallback = active && captureDuringNativeFallback
        self.processIdentifier = processIdentifier
        self.generatedAtMilliseconds = generatedAtMilliseconds
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointWidth = pointWidth
        self.pointHeight = pointHeight
        self.hotspotX = hotspotX
        self.hotspotY = hotspotY
        premultipliedRGBA = rgba
    }

    public func encoded() -> Data? {
        guard let validated = Self(
            active: active,
            captureDuringNativeFallback: captureDuringNativeFallback,
            processIdentifier: processIdentifier,
            generatedAtMilliseconds: generatedAtMilliseconds,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            pointWidth: pointWidth,
            pointHeight: pointHeight,
            hotspotX: hotspotX,
            hotspotY: hotspotY,
            rgba: premultipliedRGBA
        ) else {
            return nil
        }
        var data = Data(capacity: Self.headerByteCount + validated.premultipliedRGBA.count)
        data.append(Self.magic)
        Self.append(Self.version, to: &data)
        let flags: UInt32 = (validated.active ? 1 : 0) | (validated.captureDuringNativeFallback ? 2 : 0)
        Self.append(flags, to: &data)
        Self.append(validated.processIdentifier, to: &data)
        Self.append(UInt32(validated.pixelWidth), to: &data)
        Self.append(UInt32(validated.pixelHeight), to: &data)
        Self.append(validated.pointWidth.bitPattern, to: &data)
        Self.append(validated.pointHeight.bitPattern, to: &data)
        Self.append(validated.hotspotX.bitPattern, to: &data)
        Self.append(validated.hotspotY.bitPattern, to: &data)
        Self.append(validated.generatedAtMilliseconds, to: &data)
        data.append(validated.premultipliedRGBA)
        return data
    }

    public static func decode(_ data: Data) -> SharedCursorSnapshot? {
        let bytes = [UInt8](data)
        guard bytes.count >= headerByteCount,
              Data(bytes.prefix(8)) == magic,
              readUInt32(bytes, at: 8) == version else {
            return nil
        }
        let flags = readUInt32(bytes, at: 12)
        guard flags == 0 || flags == 1 || flags == 3 else { return nil }
        let processIdentifier = Int32(bitPattern: readUInt32(bytes, at: 16))
        let pixelWidth = Int(readUInt32(bytes, at: 20))
        let pixelHeight = Int(readUInt32(bytes, at: 24))
        let pointWidth = Double(bitPattern: readUInt64(bytes, at: 28))
        let pointHeight = Double(bitPattern: readUInt64(bytes, at: 36))
        let hotspotX = Double(bitPattern: readUInt64(bytes, at: 44))
        let hotspotY = Double(bitPattern: readUInt64(bytes, at: 52))
        let generatedAtMilliseconds = readUInt64(bytes, at: 60)
        guard pixelWidth > 0, pixelHeight > 0,
              pixelWidth <= maximumPixelSide, pixelHeight <= maximumPixelSide,
              bytes.count == headerByteCount + pixelWidth * pixelHeight * 4 else {
            return nil
        }
        return SharedCursorSnapshot(
            active: flags & 1 == 1,
            captureDuringNativeFallback: flags & 2 == 2,
            processIdentifier: processIdentifier,
            generatedAtMilliseconds: generatedAtMilliseconds,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            pointWidth: pointWidth,
            pointHeight: pointHeight,
            hotspotX: hotspotX,
            hotspotY: hotspotY,
            rgba: Data(bytes[headerByteCount...])
        )
    }

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { bytes in
            data.append(contentsOf: bytes)
        }
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | UInt32(bytes[offset + 1]) << 8
            | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }

    private static func readUInt64(_ bytes: [UInt8], at offset: Int) -> UInt64 {
        var value: UInt64 = 0
        for index in 0..<8 {
            value |= UInt64(bytes[offset + index]) << UInt64(index * 8)
        }
        return value
    }
}
