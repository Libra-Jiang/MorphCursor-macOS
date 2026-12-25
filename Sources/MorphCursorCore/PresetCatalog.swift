import Foundation

public enum PresetCatalog {
    public static func create(_ preset: CursorPreset) -> CursorSettings {
        switch preset {
        case .neonTrail:
            return CursorSettings(
                preset: .neonTrail,
                baseStyle: .cutArrow,
                refreshRate: 144,
                cursorSize: 0.72,
                accentColor: "#B1A4CE",
                rightClickColor: "#E3BC77",
                strokeWidth: 2.0,
                transitionSpeed: 8,
                velocityStretchStrength: 0.24,
                inertiaSpeed: 11,
                clickPulseDuration: 0.34,
                clickPulseSize: 26,
                glowStrength: 0
            )
        case .softDot:
            return CursorSettings(
                preset: .softDot,
                baseStyle: .dot,
                refreshRate: 144,
                followFrequency: FollowProfile.soft.frequency,
                dampingRatio: FollowProfile.soft.damping,
                cursorSize: 0.94,
                accentColor: "#FFF8EC",
                rightClickColor: "#DA9176",
                strokeWidth: 1.8,
                transitionSpeed: 8,
                velocityStretchStrength: 0.12,
                inertiaSpeed: 9,
                clickPulseDuration: 0.38,
                clickPulseSize: 20,
                glowStrength: 0
            )
        case .windowsClassic:
            return CursorSettings(
                preset: .windowsClassic,
                baseStyle: .windowsArrow,
                refreshRate: 144,
                cursorSize: 0.92,
                accentColor: "#FFFFFF",
                rightClickColor: "#8FAEC8",
                strokeWidth: 1.4,
                transitionSpeed: 9,
                velocityStretchStrength: 0.16,
                inertiaSpeed: 15,
                clickPulseDuration: 0.28,
                clickPulseSize: 22,
                glowStrength: 0
            )
        case .vibeMinimal:
            return CursorSettings(
                preset: .vibeMinimal,
                baseStyle: .chevron,
                refreshRate: 144,
                cursorSize: 0.74,
                accentColor: "#92B4A0",
                rightClickColor: "#DA9176",
                strokeWidth: 2.0,
                transitionSpeed: 9,
                velocityStretchStrength: 0.22,
                inertiaSpeed: 12,
                clickPulseDuration: 0.28,
                clickPulseSize: 22,
                glowStrength: 0
            )
        }
    }
}
