import Foundation

public final class PresetProfiles {
    private var profiles: [CursorPreset: CursorSettings] = [:]

    public init(
        activeSettings: CursorSettings,
        savedProfiles: [CursorPreset: CursorSettings]? = nil
    ) {
        for preset in CursorPreset.allCases {
            let settings: CursorSettings
            if let saved = savedProfiles?[preset] {
                var copy = saved
                copy.preset = preset
                settings = copy.normalize()
            } else {
                settings = PresetCatalog.create(preset).normalize()
            }
            profiles[preset] = settings
        }
        remember(activeSettings)
    }

    public func remember(_ settings: CursorSettings) {
        let normalized = settings.normalize()
        profiles[normalized.preset] = normalized
    }

    public func get(_ preset: CursorPreset, globalSource: CursorSettings) -> CursorSettings {
        var settings = profiles[preset] ?? PresetCatalog.create(preset)
        settings.preset = preset
        return PresetProfiles.applyGlobalSettings(settings, globalSource: globalSource)
    }

    public func reset(_ preset: CursorPreset, globalSource: CursorSettings) -> CursorSettings {
        let settings = PresetProfiles.applyGlobalSettings(
            PresetCatalog.create(preset),
            globalSource: globalSource
        )
        remember(settings)
        return settings
    }

    public func snapshot() -> [CursorPreset: CursorSettings] {
        profiles
    }

    public static func applyGlobalSettings(
        _ settings: CursorSettings,
        globalSource: CursorSettings
    ) -> CursorSettings {
        var result = settings
        result.hideNativeCursor = globalSource.hideNativeCursor
        result.shellCursorFallback = globalSource.shellCursorFallback
        result.shellCursorAnimation = globalSource.shellCursorAnimation
        result.pauseInFullscreen = globalSource.pauseInFullscreen
        result.clickAnchorSnap = globalSource.clickAnchorSnap
        result.finderEnabled = globalSource.finderEnabled
        result.finderInFullscreen = globalSource.finderInFullscreen
        result.finderZoom = globalSource.finderZoom
        result.finderStars = globalSource.finderStars
        result.finderElasticity = globalSource.finderElasticity
        result.autoStart = globalSource.autoStart
        result.showDiagnostics = globalSource.showDiagnostics
        return result
    }
}
