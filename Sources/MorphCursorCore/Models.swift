import Foundation
import simd

public enum CursorPreset: String, CaseIterable, Codable, Sendable {
    case vibeMinimal = "VibeMinimal"
    case neonTrail = "NeonTrail"
    case softDot = "SoftDot"
    case windowsClassic = "WindowsClassic"

    public init(from decoder: Decoder) throws {
        self = try decodeStringEnum(Self.self, from: decoder, fallback: .vibeMinimal)
    }

    public func encode(to encoder: Encoder) throws {
        try encodeStringEnum(self, to: encoder)
    }
}

extension CursorPreset: CodingKeyRepresentable {
    public var codingKey: any CodingKey {
        DynamicCodingKey(rawValue)
    }

    public init?<T: CodingKey>(codingKey: T) {
        guard let preset = CursorPreset(rawValue: codingKey.stringValue)
            ?? CursorPreset.allCases.first(where: {
                $0.rawValue.caseInsensitiveCompare(codingKey.stringValue) == .orderedSame
            }) else {
            return nil
        }
        self = preset
    }
}

public enum CursorBaseStyle: String, CaseIterable, Codable, Sendable {
    case adaptiveArrow = "AdaptiveArrow"
    case windowsArrow = "WindowsArrow"
    case chevron = "Chevron"
    case cutArrow = "CutArrow"
    case dot = "Dot"

    public init(from decoder: Decoder) throws {
        self = try decodeStringEnum(Self.self, from: decoder, fallback: .chevron)
    }

    public func encode(to encoder: Encoder) throws {
        try encodeStringEnum(self, to: encoder)
    }
}

public enum LinkCursorStyle: String, CaseIterable, Codable, Sendable {
    case circle = "Circle"
    case hand = "Hand"

    public init(from decoder: Decoder) throws {
        self = try decodeStringEnum(Self.self, from: decoder, fallback: .circle)
    }

    public func encode(to encoder: Encoder) throws {
        try encodeStringEnum(self, to: encoder)
    }
}

public enum ButtonAnimation: String, CaseIterable, Codable, Sendable {
    case primary = "Primary"
    case squeeze = "Squeeze"
    case secondary = "Secondary"
    case none = "None"

    public init(from decoder: Decoder) throws {
        self = try decodeStringEnum(Self.self, from: decoder, fallback: .primary)
    }

    public func encode(to encoder: Encoder) throws {
        try encodeStringEnum(self, to: encoder)
    }
}

public enum CursorColorMode: String, CaseIterable, Codable, Sendable {
    case original = "Original"
    case inverted = "Inverted"
    case swapped = "Swapped"
    case blackOnWhite = "BlackOnWhite"
    case whiteOnBlack = "WhiteOnBlack"

    public init(from decoder: Decoder) throws {
        self = try decodeStringEnum(Self.self, from: decoder, fallback: .original)
    }

    public func encode(to encoder: Encoder) throws {
        try encodeStringEnum(self, to: encoder)
    }
}

public enum CursorState: String, CaseIterable, Codable, Sendable {
    case unknown = "Unknown"
    case arrow = "Arrow"
    case link = "Link"
    case text = "Text"
    case crosshair = "Crosshair"
    case wait = "Wait"
    case appStarting = "AppStarting"
    case forbidden = "Forbidden"
    case move = "Move"
    case resizeHorizontal = "ResizeHorizontal"
    case resizeVertical = "ResizeVertical"
    case resizeDiagonalDown = "ResizeDiagonalDown"
    case resizeDiagonalUp = "ResizeDiagonalUp"
    case upArrow = "UpArrow"
    case help = "Help"

    public init(from decoder: Decoder) throws {
        self = try decodeStringEnum(Self.self, from: decoder, fallback: .unknown)
    }

    public func encode(to encoder: Encoder) throws {
        try encodeStringEnum(self, to: encoder)
    }
}

internal struct DynamicCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init(_ string: String) {
        stringValue = string
        intValue = nil
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

internal func decodeStringEnum<T>(
    _ type: T.Type,
    from decoder: Decoder,
    fallback: T
) throws -> T where T: RawRepresentable & CaseIterable, T.RawValue == String {
    let container = try decoder.singleValueContainer()
    if let raw = try? container.decode(String.self) {
        if let exact = T(rawValue: raw) {
            return exact
        }
        if let insensitive = T.allCases.first(where: {
            $0.rawValue.caseInsensitiveCompare(raw) == .orderedSame
        }) {
            return insensitive
        }
        return fallback
    }
    if let number = try? container.decode(Int.self) {
        let cases = Array(T.allCases)
        if cases.indices.contains(number) {
            return cases[number]
        }
    }
    return fallback
}

internal func encodeStringEnum<T>(_ value: T, to encoder: Encoder) throws
    where T: RawRepresentable, T.RawValue == String {
    var container = encoder.singleValueContainer()
    try container.encode(value.rawValue)
}

internal func findCodingKey(
    _ name: String,
    in keys: [DynamicCodingKey]
) -> DynamicCodingKey? {
    keys.first(where: { $0.stringValue.caseInsensitiveCompare(name) == .orderedSame })
}

internal func decodeValue<T: Decodable>(
    _ type: T.Type,
    from container: KeyedDecodingContainer<DynamicCodingKey>,
    key name: String,
    fallback: T
) throws -> T {
    guard let key = findCodingKey(name, in: container.allKeys) else {
        return fallback
    }
    guard try !container.decodeNil(forKey: key) else {
        return fallback
    }
    return try container.decode(type, forKey: key)
}

public struct FollowProfile: Equatable, Sendable {
    public let frequency: Double
    public let damping: Double

    public init(frequency: Double, damping: Double) {
        self.frequency = frequency
        self.damping = damping
    }

    public static let soft = FollowProfile(frequency: 18, damping: 1.00)
    public static let balanced = FollowProfile(frequency: 24, damping: 0.86)
    public static let responsive = FollowProfile(frequency: 28, damping: 0.94)

    public static func fromFrequency(_ frequency: Double) -> FollowProfile {
        guard frequency.isFinite else {
            return .balanced
        }
        if frequency < 21 {
            return .soft
        }
        if frequency > 26 {
            return .responsive
        }
        return .balanced
    }
}

public struct CursorColors: Equatable, Sendable {
    public static let defaultOutline = "#E10A0F14"

    public var fill: String
    public var outline: String

    public init(_ fill: String, _ outline: String) {
        self.fill = fill
        self.outline = outline
    }

    public static func bothTransparent(fill: String?, outline: String?) -> Bool {
        guard let fill, let outline else {
            return false
        }
        return fill.count == 9 && fill.hasPrefix("#00")
            && outline.count == 9 && outline.hasPrefix("#00")
    }

    public static func isMonochrome(_ mode: CursorColorMode) -> Bool {
        mode == .blackOnWhite || mode == .whiteOnBlack
    }

    public static func resolve(_ settings: CursorSettings) -> CursorColors {
        CursorColors(settings.accentColor, settings.outlineColor).transform(settings.colorMode)
    }

    public func transform(_ mode: CursorColorMode) -> CursorColors {
        switch mode {
        case .inverted:
            return CursorColors(invert(fill), invert(outline))
        case .swapped:
            return CursorColors(outline, fill)
        case .blackOnWhite:
            return CursorColors("#000000", "#FFFFFF")
        case .whiteOnBlack:
            return CursorColors("#FFFFFF", "#000000")
        case .original:
            return self
        }
    }

    private func invert(_ value: String) -> String {
        guard value.count == 7 || value.count == 9 else {
            return value
        }
        let rgbStart = value.index(value.endIndex, offsetBy: -6)
        let rgbText = String(value[rgbStart...])
        guard let rgb = UInt32(rgbText, radix: 16) else {
            return value
        }
        let prefix = String(value[..<rgbStart])
        return prefix + String(format: "%06X", rgb ^ 0xFFFFFF)
    }
}

public struct CursorSnapshot: Equatable, Sendable {
    public var screenX: Double
    public var screenY: Double
    public var state: CursorState
    public var isVisible: Bool
    public var isLeftButtonDown: Bool
    public var isRightButtonDown: Bool
    public var handle: UInt
    public var isMiddleButtonDown: Bool

    public init(
        screenX: Double,
        screenY: Double,
        state: CursorState,
        isVisible: Bool,
        isLeftButtonDown: Bool,
        isRightButtonDown: Bool,
        handle: UInt,
        isMiddleButtonDown: Bool = false
    ) {
        self.screenX = screenX
        self.screenY = screenY
        self.state = state
        self.isVisible = isVisible
        self.isLeftButtonDown = isLeftButtonDown
        self.isRightButtonDown = isRightButtonDown
        self.handle = handle
        self.isMiddleButtonDown = isMiddleButtonDown
    }
}
