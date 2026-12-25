import AppKit
import SwiftUI

enum Warm {
    static let background = Color(red: 0.980, green: 0.976, blue: 0.961)
    static let paper = Color(red: 1.000, green: 0.996, blue: 0.984)
    static let pine = Color(red: 0.255, green: 0.392, blue: 0.345)
    static let pineDeep = Color(red: 0.176, green: 0.294, blue: 0.247)
    static let ink = Color(red: 0.161, green: 0.200, blue: 0.184)
    static let muted = Color(red: 0.408, green: 0.424, blue: 0.400)
    static let edge = Color(red: 0.886, green: 0.878, blue: 0.851)
    static let softGreen = Color(red: 0.910, green: 0.937, blue: 0.910)
    static let selected = Color(red: 0.910, green: 0.937, blue: 0.910)
    static let mint = Color(red: 0.573, green: 0.706, blue: 0.627)
    static let coral = Color(red: 0.855, green: 0.569, blue: 0.463)
    static let warning = Color(red: 0.72, green: 0.38, blue: 0.27)
}

struct WarmCardModifier: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Warm.paper)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(Warm.edge, lineWidth: 1)
            )
    }
}

extension View {
    func warmCard(padding: CGFloat = 16) -> some View {
        modifier(WarmCardModifier(padding: padding))
    }
}

struct WarmPrimaryButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 6 : 8)
            .background(
                (configuration.isPressed ? Warm.pineDeep : Warm.pine)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct WarmSecondaryButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .medium))
            .foregroundStyle(Warm.ink)
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 5 : 7)
            .background(configuration.isPressed ? Warm.softGreen : Warm.paper)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        configuration.isPressed ? Warm.pine : Warm.edge,
                        lineWidth: 1
                    )
            )
    }
}

extension Color {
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
        let alpha: Double
        let red: Double
        let green: Double
        let blue: Double
        if digits.count == 8 {
            alpha = Double((value >> 24) & 0xFF) / 255
            red = Double((value >> 16) & 0xFF) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
        } else {
            alpha = 1
            red = Double((value >> 16) & 0xFF) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
        }
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

extension NSColor {
    convenience init?(hex: String) {
        guard let color = Color(hex: hex) else {
            return nil
        }
        self.init(color)
    }

    func toHex(preserveAlpha: Bool) -> String? {
        guard let color = usingColorSpace(.sRGB) else {
            return nil
        }
        let red = Int((color.redComponent * 255).rounded())
        let green = Int((color.greenComponent * 255).rounded())
        let blue = Int((color.blueComponent * 255).rounded())
        let alpha = Int((color.alphaComponent * 255).rounded())
        if preserveAlpha || alpha < 254 {
            return String(format: "#%02X%02X%02X%02X", alpha, red, green, blue)
        }
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

enum CursorPalette {
    static var helpCursor: NSCursor {
        let selector = Selector(("_helpCursor"))
        if NSCursor.responds(to: selector),
           let value = NSCursor.perform(selector)?.takeUnretainedValue() as? NSCursor {
            return value
        }
        return .arrow
    }

    static func resetToArrow() {
        NSCursor.arrow.set()
    }
}
