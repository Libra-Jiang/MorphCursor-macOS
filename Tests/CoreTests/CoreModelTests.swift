import Foundation
import MorphCursorCore

func testSettingsClampAndDefaults() throws {
    var settings = CursorSettings()
    settings.refreshRate = 1000
    settings.followFrequency = -2
    settings.dampingRatio = 9
    settings.cursorSize = 10
    settings.strokeWidth = 99
    settings.transitionSpeed = 100
    settings.velocityStretchStrength = 10
    settings.inertiaSpeed = 100
    settings.clickPulseDuration = 0
    settings.clickPulseSize = 100
    settings.glowStrength = -1
    let normalized = settings.normalize()

    try checkEqual(normalized.refreshRate, 240, "refresh rate")
    try checkClose(normalized.followFrequency, 18, "follow frequency")
    try checkClose(normalized.dampingRatio, 1, "damping ratio")
    try checkClose(normalized.cursorSize, 3, "cursor size")
    try checkClose(normalized.strokeWidth, 4, "stroke width")
    try checkClose(normalized.transitionSpeed, 30, "transition speed")
    try checkClose(normalized.velocityStretchStrength, 5, "stretch")
    try checkClose(normalized.inertiaSpeed, 30, "inertia speed")
    try checkClose(normalized.clickPulseDuration, 0.1, "pulse duration")
    try checkClose(normalized.clickPulseSize, 64, "pulse size")
    try checkClose(normalized.glowStrength, 0, "glow")

    let defaults = CursorSettings().normalize()
    try check(defaults.hideNativeCursor, "native cursor hiding default")
    try check(defaults.shellCursorFallback, "shell fallback default")
    try check(!defaults.autoStart, "auto start is opt-in")
    try check(defaults.pauseInFullscreen, "fullscreen pause default")
    try check(defaults.clickAnchorSnap, "anchor snap default")
    try check(defaults.finderEnabled, "finder default")
    try check(!defaults.finderInFullscreen, "fullscreen finder opt-in default")
    try checkEqual(defaults.finderZoom, 7, "finder zoom default")
    try checkEqual(defaults.finderElasticity, 2, "finder elasticity default")
    try check(defaults.finderStars, "finder stars default")
    try checkEqual(defaults.linkStyle, .circle, "link style default")

    var migrated = CursorSettings()
    migrated.preset = .softDot
    migrated.cursorSize = 0.78
    migrated.animationRevision = 2
    let migratedSettings = migrated.normalize()
    try checkClose(migratedSettings.cursorSize, 0.94, "legacy dot size")
    try checkEqual(migratedSettings.animationRevision, 3, "animation revision migration")

    migrated.cursorSize = 1.2
    try checkClose(migrated.normalize().cursorSize, 1.2, "custom dot size preserved")
}

func testFollowSettingsMigration() throws {
    let cases: [(Double, Double, Double)] = [
        (2, 18, 1),
        (18, 18, 1),
        (20, 18, 1),
        (21, 24, 0.86),
        (24, 24, 0.86),
        (26, 24, 0.86),
        (27.95, 28, 0.94),
        (28, 28, 0.94),
        (60, 28, 0.94),
        (.nan, 24, 0.86)
    ]
    for (raw, frequency, damping) in cases {
        var settings = CursorSettings()
        settings.followFrequency = raw
        settings.dampingRatio = 2
        let normalized = settings.normalize()
        try checkClose(normalized.followFrequency, frequency, "migration \(raw)")
        try checkClose(normalized.dampingRatio, damping, "migration damping \(raw)")
        try checkEqual(normalized.normalize(), normalized, "stable normalization \(raw)")
    }

    let theme = try CursorThemeCodec.deserialize(
        #"{"schemaVersion":1,"name":"Legacy","settings":{"followFrequency":2,"dampingRatio":0.2}}"#
    )
    try checkClose(theme.settings.followFrequency, 18, "legacy theme frequency")
    try checkClose(theme.settings.dampingRatio, 1, "legacy theme damping")
    try check(
        !theme.settings.finderInFullscreen,
        "legacy theme defaults fullscreen finder off"
    )
}

func testPointerColors() throws {
    let colors = CursorColors("#8070F6D2", "#0A0F14")
    let inverted = colors.transform(.inverted)
    try checkEqual(inverted, CursorColors("#808F092D", "#F5F0EB"), "RGB complement preserves alpha")
    try checkEqual(inverted.transform(.inverted), colors, "double inversion")
    let swapped = colors.transform(.swapped)
    try checkEqual(swapped, CursorColors("#0A0F14", "#8070F6D2"), "fill and outline swap")
    try checkEqual(swapped.transform(.swapped), colors, "double swap")
    try checkEqual(colors.transform(.blackOnWhite), CursorColors("#000000", "#FFFFFF"), "black fill")
    try checkEqual(colors.transform(.whiteOnBlack), CursorColors("#FFFFFF", "#000000"), "white fill")
    try check(CursorColors.isMonochrome(.blackOnWhite), "black on white monochrome")
    try check(CursorColors.isMonochrome(.whiteOnBlack), "white on black monochrome")
    try check(!CursorColors.isMonochrome(.inverted), "inversion is not monochrome")
    try check(
        CursorColors.bothTransparent(fill: "#00ABCDEF", outline: "#00000000"),
        "both transparent"
    )
    try check(
        !CursorColors.bothTransparent(fill: "#10ABCDEF", outline: "#00000000"),
        "one visible color"
    )

    var settings = CursorSettings()
    settings.accentColor = "#FFEEDD"
    settings.outlineColor = "#80462412"
    settings.rightClickColor = "#F3B440"
    settings.colorMode = .blackOnWhite
    let normalized = settings.normalize()
    let restored = try CursorThemeCodec.deserialize(CursorThemeCodec.serialize(normalized)).settings
    try checkEqual(restored, normalized, "color round trip")
    let resolved = CursorColors.resolve(normalized)
    try checkEqual(resolved, CursorColors("#000000", "#FFFFFF"), "resolved monochrome")
    let original = normalized
    var originalMode = original
    originalMode.colorMode = .original
    try checkEqual(
        CursorColors.resolve(originalMode),
        CursorColors("#FFEEDD", "#80462412"),
        "monochrome retains raw palette"
    )

    var invalid = CursorSettings()
    invalid.accentColor = "turquoise"
    invalid.rightClickColor = "orange"
    let normalizedInvalid = invalid.normalize()
    try checkEqual(normalizedInvalid.accentColor, "#70F6D2", "accent fallback")
    try checkEqual(normalizedInvalid.rightClickColor, "#FF987A", "right-click fallback")

    var invisible = CursorSettings()
    invisible.accentColor = "#00ABCDEF"
    invisible.outlineColor = "#00000000"
    try checkEqual(
        invisible.normalize().outlineColor,
        CursorColors.defaultOutline,
        "invisible palette gets visible outline"
    )

    let legacy = try CursorThemeCodec.deserialize(
        ##"{"settings":{"accentColor":"#ABABAB"}}"##
    ).settings
    try checkEqual(
        CursorColors.resolve(legacy),
        CursorColors("#ABABAB", CursorColors.defaultOutline),
        "legacy appearance"
    )
}

func testPresetCatalogAndProfiles() throws {
    let minimal = PresetCatalog.create(.vibeMinimal)
    let cut = PresetCatalog.create(.neonTrail)
    let dot = PresetCatalog.create(.softDot)
    let windows = PresetCatalog.create(.windowsClassic)

    try checkEqual(minimal.baseStyle, .chevron, "V base style")
    try checkEqual(cut.baseStyle, .cutArrow, "cut arrow base style")
    try checkEqual(dot.baseStyle, .dot, "soft dot base style")
    try checkEqual(windows.baseStyle, .windowsArrow, "Windows classic base style")
    try checkEqual(minimal.accentColor, "#92B4A0", "V accent")
    try checkEqual(cut.accentColor, "#B1A4CE", "cut accent")
    try checkEqual(dot.accentColor, "#FFF8EC", "dot accent")
    try checkEqual(windows.accentColor, "#FFFFFF", "Windows accent")
    try checkEqual(dot.followFrequency, 18, "soft dot follow profile")
    try checkEqual(dot.dampingRatio, 1, "soft dot damping")
    for preset in CursorPreset.allCases {
        let defaults = PresetCatalog.create(preset)
        try checkEqual(defaults.refreshRate, 144, "\(preset) refresh")
        try checkEqual(defaults.leftButtonAnimation, .primary, "\(preset) left binding")
        try checkEqual(defaults.middleButtonAnimation, .squeeze, "\(preset) middle binding")
        try checkEqual(defaults.rightButtonAnimation, .secondary, "\(preset) right binding")
        try check(defaults.glowStrength == 0, "\(preset) glow")
        try check(defaults.velocityStretchStrength > 0, "\(preset) inertia")
    }

    var saved = PresetCatalog.create(.softDot)
    saved.linkStyle = .hand
    saved.cursorSize = 1.37
    saved.inertiaSpeed = 17
    saved.finderZoom = 5
    saved.finderStars = false
    saved.finderElasticity = 3
    saved.releaseBounceEnergy = 3
    let profiles = PresetProfiles(activeSettings: minimal)
    profiles.remember(saved)
    var finderGlobal = minimal
    finderGlobal.finderZoom = 5
    finderGlobal.finderInFullscreen = true
    finderGlobal.finderStars = false
    finderGlobal.finderElasticity = 3
    let restored = profiles.get(.softDot, globalSource: finderGlobal)
    try checkEqual(restored.linkStyle, .hand, "preset remembers link style")
    try checkClose(restored.cursorSize, 1.37, "preset remembers size")
    try checkClose(restored.inertiaSpeed, 17, "preset remembers inertia speed")
    try checkEqual(restored.finderZoom, 5, "global finder zoom applied")
    try check(restored.finderInFullscreen, "global fullscreen finder applied")
    try check(!restored.finderStars, "global finder stars applied")
    try checkEqual(restored.finderElasticity, 3, "global finder elasticity applied")
    try checkClose(restored.releaseBounceEnergy, 3, "preset remembers bounce energy")

    var global = PresetCatalog.create(.vibeMinimal)
    global.hideNativeCursor = false
    global.shellCursorFallback = false
    global.autoStart = true
    global.showDiagnostics = true
    global.pauseInFullscreen = false
    global.clickAnchorSnap = false
    let globalProfiles = PresetProfiles(activeSettings: global)
    var changed = PresetCatalog.create(.neonTrail)
    changed.cursorSize = 2.2
    globalProfiles.remember(changed)
    let reset = globalProfiles.reset(.neonTrail, globalSource: global)
    let expected = PresetCatalog.create(.neonTrail)
    try checkClose(reset.cursorSize, expected.cursorSize, "reset preset size")
    try check(!reset.hideNativeCursor, "global native cursor setting")
    try check(!reset.shellCursorFallback, "global shell fallback setting")
    try check(reset.autoStart, "global auto start setting")
    try check(reset.showDiagnostics, "global diagnostics setting")
    try check(!reset.pauseInFullscreen, "global fullscreen setting")
    try check(!reset.clickAnchorSnap, "global snap setting")
    try checkEqual(reset.leftButtonAnimation, expected.leftButtonAnimation, "reset bindings")

    let json = try JSONEncoder().encode(profiles.snapshot())
    let jsonText = String(decoding: json, as: UTF8.self)
    try check(jsonText.contains(#""VibeMinimal""#), "profile keys use upstream enum names")
    let decoded = try JSONDecoder().decode(
        [CursorPreset: CursorSettings].self,
        from: json
    )
    let roundTripped = PresetProfiles(
        activeSettings: minimal,
        savedProfiles: decoded
    ).get(.softDot, globalSource: minimal)
    try checkClose(roundTripped.cursorSize, 1.37, "profile dictionary round trip")
    try checkEqual(roundTripped.linkStyle, .hand, "profile dictionary link style")
}

func testButtonAndLinkDefaults() throws {
    let original = try CursorThemeCodec.deserialize(#"{"settings":{}}"#).settings
    try checkEqual(original.leftButtonAnimation, .primary, "left binding default")
    try checkEqual(original.middleButtonAnimation, .squeeze, "middle binding default")
    try checkEqual(original.rightButtonAnimation, .secondary, "right binding default")
    try checkClose(original.releaseBounceEnergy, 1, "release energy default")

    var custom = PresetCatalog.create(.windowsClassic)
    custom.leftButtonAnimation = .none
    custom.middleButtonAnimation = .primary
    custom.rightButtonAnimation = .primary
    let profiles = PresetProfiles(activeSettings: custom)
    let other = profiles.get(.softDot, globalSource: custom)
    try checkEqual(other, PresetCatalog.create(.softDot), "another preset keeps bindings")
    try checkEqual(profiles.get(custom.preset, globalSource: other), custom, "restore bindings")
    let theme = try CursorThemeCodec.deserialize(CursorThemeCodec.serialize(custom))
    try checkEqual(theme.settings, custom, "bindings survive theme export")
    try checkEqual(
        profiles.reset(custom.preset, globalSource: custom),
        PresetCatalog.create(custom.preset),
        "reset restores bindings"
    )

    let legacy = try JSONDecoder().decode(
        CursorSettings.self,
        from: Data(
            #"{"middleButtonAnimation":"bogus","rightButtonAnimation":999,"leftButtonAnimation":"primary"}"#.utf8
        )
    )
    try checkEqual(legacy.leftButtonAnimation, .primary, "case-insensitive animation")
    try checkEqual(legacy.middleButtonAnimation, .squeeze, "invalid middle binding fallback")
    try checkEqual(legacy.rightButtonAnimation, .secondary, "invalid right binding fallback")
}

func testThemeCodec() throws {
    var original = PresetCatalog.create(.neonTrail)
    original.linkStyle = .hand
    original.hideNativeCursor = false
    original.cursorSize = 1.17
    original.pauseInFullscreen = false
    original.finderInFullscreen = true
    original.clickAnchorSnap = false
    let json = CursorThemeCodec.serialize(original, name: "Round Trip")
    let imported = try CursorThemeCodec.deserialize(json)
    try checkEqual(imported.name, "Round Trip", "theme name")
    try checkEqual(imported.schemaVersion, 1, "theme schema")
    try checkEqual(imported.settings.preset, .neonTrail, "theme preset")
    try checkEqual(imported.settings.linkStyle, .hand, "theme link style")
    try check(!imported.settings.hideNativeCursor, "theme native cursor mode")
    try checkClose(imported.settings.cursorSize, 1.17, "theme cursor size")
    try check(!imported.settings.pauseInFullscreen, "theme fullscreen flag")
    try check(imported.settings.finderInFullscreen, "theme fullscreen finder flag")
    try check(!imported.settings.clickAnchorSnap, "theme snap flag")

    let unsafe = try CursorThemeCodec.deserialize(
        #"{"schemaVersion":1,"name":"Unsafe","settings":{"refreshRate":999,"accentColor":"invalid"}}"#
    )
    try checkEqual(unsafe.settings.refreshRate, 240, "import refresh rate")
    try checkEqual(unsafe.settings.accentColor, "#70F6D2", "import accent")

    let legacyTrail = try CursorThemeCodec.deserialize(
        #"{"schemaVersion":1,"name":"Legacy Trail","settings":{"preset":"VibeMinimal","trailLength":24,"trailFadeDuration":1.5}}"#
    )
    let exported = CursorThemeCodec.serialize(legacyTrail.settings, name: "Without Trail")
    try check(!exported.localizedCaseInsensitiveContains("trailLength"), "trail length removed")
    try check(
        !exported.localizedCaseInsensitiveContains("trailFadeDuration"),
        "trail fade removed"
    )

    let caseInsensitive = try CursorThemeCodec.deserialize(
        ##"{"SCHEMAVERSION":1,"NAME":"Case","SETTINGS":{"ACCENTCOLOR":"#123456","PauseInFullscreen":false}}"##
    )
    try checkEqual(caseInsensitive.name, "Case", "case-insensitive name")
    try checkEqual(caseInsensitive.settings.accentColor, "#123456", "case-insensitive settings")
    try check(!caseInsensitive.settings.pauseInFullscreen, "case-insensitive bool")

    let missingSettings = try CursorThemeCodec.deserialize(
        #"{"schemaVersion":1,"name":"Default"}"#
    )
    try checkEqual(
        missingSettings.settings,
        PresetCatalog.create(.vibeMinimal).normalize(),
        "missing settings use document default"
    )

    do {
        _ = try CursorThemeCodec.deserialize(
            #"{"schemaVersion":99,"name":"Future","settings":{}}"#
        )
        throw TestFailure(message: "schema accepted")
    } catch CursorThemeError.unsupportedSchemaVersion(let version) {
        try checkEqual(version, 99, "unsupported schema version")
    }

    do {
        _ = try CursorThemeCodec.deserialize(#"{"settings":null}"#)
        throw TestFailure(message: "null settings accepted")
    } catch CursorThemeError.missingSettings {
    }

    do {
        _ = try CursorThemeCodec.deserialize("   ")
        throw TestFailure(message: "empty theme accepted")
    } catch CursorThemeError.empty {
    }

    let legacySettings = try JSONDecoder().decode(
        CursorSettings.self,
        from: Data(#"{"preset":"VibeMinimal","cursorSize":0.9}"#.utf8)
    )
    try check(legacySettings.pauseInFullscreen, "legacy fullscreen default")
    try check(legacySettings.clickAnchorSnap, "legacy snap default")
    let explicitFalse = try JSONDecoder().decode(
        CursorSettings.self,
        from: Data(#"{"pauseInFullscreen":false,"clickAnchorSnap":false}"#.utf8)
    )
    try check(!explicitFalse.pauseInFullscreen, "explicit false preserved")
    try check(!explicitFalse.clickAnchorSnap, "explicit false preserved")
}

func testVisibilityPolicy() throws {
    var settings = CursorSettings()
    func staticTheme(
        enabled: Bool = true,
        shell: Bool = false,
        fullscreen: Bool = false
    ) -> Bool {
        CursorVisibilityPolicy.shouldUseStaticTheme(
            settings: settings,
            animationEnabled: enabled,
            secureDesktop: false,
            protectedShell: shell,
            elevatedWindow: false,
            fullscreen: fullscreen
        )
    }
    try check(!staticTheme(), "desktop stays animated")
    try check(staticTheme(enabled: false), "manual pause uses static theme")
    try check(staticTheme(fullscreen: true), "fullscreen uses static theme")
    try check(staticTheme(shell: true), "shell uses static theme")
    settings.pauseInFullscreen = false
    try check(!staticTheme(fullscreen: true), "fullscreen preference disabled")
    try check(staticTheme(shell: true, fullscreen: true), "shell preference separate")
    settings.shellCursorFallback = false
    try check(!staticTheme(shell: true), "shell fallback disabled")
    try check(staticTheme(enabled: false), "manual pause remains")
    settings.hideNativeCursor = false
    try check(!staticTheme(enabled: false, shell: true, fullscreen: true), "native opt-out")

    settings = CursorSettings()
    func animated(
        running: Bool = true,
        secure: Bool = false,
        shell: Bool = true,
        elevated: Bool = false,
        fullscreen: Bool = false
    ) -> Bool {
        CursorVisibilityPolicy.shouldAnimateShell(
            settings: settings,
            animationEnabled: running,
            secureDesktop: secure,
            protectedShell: shell,
            elevatedWindow: elevated,
            fullscreen: fullscreen
        )
    }
    try check(animated(), "shell animation enabled")
    try check(!animated(running: false), "paused shell")
    try check(!animated(secure: true), "secure desktop shell")
    try check(!animated(shell: false), "non-shell")
    try check(!animated(elevated: true), "elevated shell")
    try check(!animated(fullscreen: true), "fullscreen shell")
    settings.shellCursorAnimation = false
    try check(!animated(), "shell animation preference")
    settings.shellCursorAnimation = true
    settings.shellCursorFallback = false
    try check(!animated(), "shell fallback gate")
    settings.shellCursorFallback = true
    settings.hideNativeCursor = false
    try check(!animated(), "native cursor opt-out gate")

    try check(
        !CursorVisibilityPolicy.shouldRenderOverlay(
            state: .unknown,
            shellFallbackEnabled: true,
            pointerOverProtectedShell: false
        ),
        "unknown custom cursor yields"
    )
    for state in CursorState.allCases where state != .unknown {
        try check(
            CursorVisibilityPolicy.shouldRenderOverlay(
                state: state,
                shellFallbackEnabled: true,
                pointerOverProtectedShell: true
            ),
            "\(state) uses the macOS shell overlay"
        )
        try check(
            !CursorVisibilityPolicy.shouldRenderOverlay(
                state: state,
                shellFallbackEnabled: false,
                pointerOverProtectedShell: true
            ),
            "\(state) respects native shell preference"
        )
    }
    try check(
        CursorVisibilityPolicy.shouldRenderOverlay(
            state: .help,
            shellFallbackEnabled: true,
            pointerOverProtectedShell: false
        ),
        "help renders on desktop"
    )
    try check(
        !CursorVisibilityPolicy.shouldRenderOverlay(
            state: .arrow,
            shellFallbackEnabled: false,
            pointerOverProtectedShell: false,
            pointerOverElevatedWindow: true
        ),
        "elevated window yields"
    )
    try check(
        !CursorVisibilityPolicy.shouldRenderOverlay(
            state: .arrow,
            shellFallbackEnabled: true,
            pointerOverProtectedShell: false,
            fullscreenYieldActive: true
        ),
        "fullscreen yields"
    )

    var finderSettings = CursorSettings()
    try check(
        CursorVisibilityPolicy.shouldBlockFinder(
            settings: finderSettings,
            fullscreenDetected: true,
            staticMode: true,
            protectedSurface: false
        ),
        "fullscreen finder blocked by default"
    )
    try check(
        CursorVisibilityPolicy.shouldBlockFinder(
            settings: finderSettings,
            fullscreenDetected: true,
            staticMode: false,
            protectedSurface: false
        ),
        "fullscreen finder blocked even with fullscreen pause disabled"
    )
    finderSettings.finderInFullscreen = true
    try check(
        !CursorVisibilityPolicy.shouldBlockFinder(
            settings: finderSettings,
            fullscreenDetected: true,
            staticMode: true,
            protectedSurface: false
        ),
        "fullscreen finder opt-in overrides static mode"
    )
    try check(
        CursorVisibilityPolicy.shouldBlockFinder(
            settings: finderSettings,
            fullscreenDetected: true,
            staticMode: true,
            protectedSurface: true
        ),
        "protected system surface remains blocked"
    )
    finderSettings.finderEnabled = false
    try check(
        CursorVisibilityPolicy.shouldBlockFinder(
            settings: finderSettings,
            fullscreenDetected: true,
            staticMode: true,
            protectedSurface: false
        ),
        "finder master toggle still disables fullscreen finder"
    )
}

func testSnowShotScreenshotCursorResolution() throws {
    let moveFingerprint =
        "16x16:4dd827193a9a20ff827ce2414d841524d19a8c7217179ff0c9e6417516a84fde"

    try check(
        CursorVisibilityPolicy.isSnowShotApplication(
            bundleIdentifier: "com.snowshot.snow_shot",
            ownerName: "Snow Shot"
        ),
        "SnowShot application"
    )
    try check(
        CursorVisibilityPolicy.isSnowShotApplication(
            bundleIdentifier: "com.snowshot.snow_shot_mini",
            ownerName: nil
        ),
        "SnowShot Mini application"
    )
    try check(
        CursorVisibilityPolicy.isSnowShotApplication(
            bundleIdentifier: nil,
            ownerName: "SnowShot"
        ),
        "SnowShot owner fallback"
    )
    try check(
        !CursorVisibilityPolicy.isSnowShotApplication(
            bundleIdentifier: "com.example.viewer",
            ownerName: "Preview"
        ),
        "unrelated application"
    )

    try checkEqual(
        CursorVisibilityPolicy.resolveScreenshotCursorState(
            systemState: .unknown,
            fingerprint: moveFingerprint,
            bundleIdentifier: "com.snowshot.snow_shot",
            ownerName: "Snow Shot"
        ),
        .move,
        "SnowShot selection move cursor"
    )
    try checkEqual(
        CursorVisibilityPolicy.resolveScreenshotCursorState(
            systemState: .unknown,
            fingerprint: moveFingerprint,
            bundleIdentifier: "com.snowshot.snow_shot_mini",
            ownerName: nil
        ),
        .move,
        "SnowShot Mini selection move cursor"
    )
    try checkEqual(
        CursorVisibilityPolicy.resolveScreenshotCursorState(
            systemState: .resizeVertical,
            fingerprint: moveFingerprint,
            bundleIdentifier: "com.snowshot.snow_shot",
            ownerName: "Snow Shot"
        ),
        .resizeVertical,
        "known SnowShot resize cursor preserved"
    )
    try checkEqual(
        CursorVisibilityPolicy.resolveScreenshotCursorState(
            systemState: .unknown,
            fingerprint: "16x16:different",
            bundleIdentifier: "com.snowshot.snow_shot",
            ownerName: "Snow Shot"
        ),
        .arrow,
        "unknown SnowShot cursor falls back to arrow"
    )
    try checkEqual(
        CursorVisibilityPolicy.resolveScreenshotCursorState(
            systemState: .unknown,
            fingerprint: moveFingerprint,
            bundleIdentifier: "com.apple.screencaptureui",
            ownerName: "screencapture"
        ),
        .arrow,
        "other screenshot tool falls back to arrow"
    )

    let familyCases: [(Int, CursorVisibilityPolicy.SnowShotWindowFamily)] = [
        (0, .normal),
        (24, .normal),
        (25, .desktopToolbar),
        (152, .desktopToolbar),
        (153, .pinned),
        (280, .pinned),
        (281, .normal),
        (871, .normal),
        (872, .captureOverlay),
        (999, .captureOverlay),
        (1_000, .screenshot),
        (1_127, .screenshot)
    ]
    try check(
        !CursorVisibilityPolicy.isSnowShotApplication(
            bundleIdentifier: "org.example.notes",
            ownerName: "Snow Shot"
        ),
        "app name cannot override an unrelated bundle"
    )
    try check(
        !CursorVisibilityPolicy.isSnowShotApplication(bundleIdentifier: nil, ownerName: "SnowShot Archive"),
        "partial owner name cannot trigger a capture fallback"
    )
    for (layer, expected) in familyCases {
        for state in CursorState.allCases where state != .unknown {
            try checkEqual(
                CursorVisibilityPolicy.resolveSnowShotCursorState(
                    systemState: state,
                    fingerprint: moveFingerprint,
                    layer: layer
                ),
                state,
                "known cursor preserved across SnowShot window families"
            )
        }
        try checkEqual(
            CursorVisibilityPolicy.snowShotWindowFamily(layer: layer),
            expected,
            "SnowShot window family at layer \(layer)"
        )
    }
    try checkEqual(
        CursorVisibilityPolicy.resolveSnowShotCursorState(
            systemState: .unknown,
            fingerprint: nil,
            layer: 153
        ),
        .move,
        "unknown pinned cursor stays visible as move"
    )
    try checkEqual(
        CursorVisibilityPolicy.resolveSnowShotCursorState(
            systemState: .unknown,
            fingerprint: nil,
            layer: 872
        ),
        .crosshair,
        "unknown capture overlay cursor stays visible as crosshair"
    )
    try checkEqual(
        CursorVisibilityPolicy.resolveSnowShotCursorState(
            systemState: .unknown,
            fingerprint: nil,
            layer: 1000
        ),
        .arrow,
        "unknown screenshot cursor stays visible as arrow"
    )
    try checkEqual(
        CursorVisibilityPolicy.resolveSnowShotCursorState(
            systemState: .link,
            fingerprint: nil,
            layer: 1000
        ),
        .link,
        "known SnowShot cursor is preserved"
    )
}

func testSharedCursorSnapshotCodec() throws {
    let pixels = Data([255, 0, 0, 255, 10, 20, 30, 128])
    let snapshot = SharedCursorSnapshot(
        processIdentifier: 1234,
        generatedAtMilliseconds: 1_798_522_371_000,
        pixelWidth: 2,
        pixelHeight: 1,
        pointWidth: 1,
        pointHeight: 0.5,
        hotspotX: 0.25,
        hotspotY: 0.5,
        rgba: pixels
    )
    guard let snapshot, let encoded = snapshot.encoded() else {
        throw TestFailure(message: "valid shared cursor snapshot could not encode")
    }
    try checkEqual(encoded.count, SharedCursorSnapshot.headerByteCount + pixels.count, "snapshot size")
    try checkEqual(Array(encoded.prefix(8)), Array("MORPHCUR".utf8), "snapshot magic")
    try checkEqual(SharedCursorSnapshot.decode(encoded), snapshot, "snapshot round trip")
    var fallback = encoded
    fallback[12] = 3
    try checkEqual(SharedCursorSnapshot.decode(fallback)?.encoded(), fallback, "capture-only fallback")
    fallback[12] = 2
    try check(SharedCursorSnapshot.decode(fallback) == nil, "inactive fallback rejected")
    fallback[12] = 5
    try check(SharedCursorSnapshot.decode(fallback) == nil, "unknown snapshot flags rejected")

    try check(
        SharedCursorSnapshot(
            processIdentifier: 0,
            generatedAtMilliseconds: 1,
            pixelWidth: 1,
            pixelHeight: 1,
            pointWidth: 1,
            pointHeight: 1,
            hotspotX: 0,
            hotspotY: 0,
            rgba: Data(repeating: 0, count: 4)
        ) == nil,
        "invalid pid rejected"
    )
    try check(
        SharedCursorSnapshot(
            processIdentifier: 10,
            generatedAtMilliseconds: 1,
            pixelWidth: 2,
            pixelHeight: 2,
            pointWidth: .nan,
            pointHeight: 2,
            hotspotX: 0,
            hotspotY: 0,
            rgba: Data(repeating: 0, count: 16)
        ) == nil,
        "non-finite point size rejected"
    )
    try check(
        SharedCursorSnapshot(
            processIdentifier: 10,
            generatedAtMilliseconds: 1,
            pixelWidth: 2,
            pixelHeight: 2,
            pointWidth: 2,
            pointHeight: 2,
            hotspotX: 3,
            hotspotY: 0,
            rgba: Data(repeating: 0, count: 16)
        ) == nil,
        "out-of-bounds hotspot rejected"
    )

    var wrongMagic = encoded
    wrongMagic[0] = 0
    try check(SharedCursorSnapshot.decode(wrongMagic) == nil, "wrong magic rejected")
    var truncated = encoded
    truncated.removeLast()
    try check(SharedCursorSnapshot.decode(truncated) == nil, "truncated pixels rejected")
}

func testProtectedShellRouting() throws {
    for host in ["GameBar", "gamebar", "XboxGameBar"] {
        try check(
            ProtectedShellClassifier.isProtectedSurface(
                processName: host,
                windowClass: "Widget",
                rootWindowClass: "Windows.UI.Core.CoreWindow"
            ),
            "\(host) protected"
        )
        try check(
            ProtectedShellClassifier.isProtectedSurface(
                processName: "msedgewebview2",
                windowClass: "InputSite",
                rootWindowClass: "Root",
                rootProcessName: host
            ),
            "\(host) child protected"
        )
    }
    for other in ["GameBarFTServer", "GameBarHelper", "Xbox", "GameOverlayUI", "Game"] {
        try check(
            !ProtectedShellClassifier.isProtectedSurface(
                processName: other,
                windowClass: "Widget",
                rootWindowClass: "Windows.UI.Core.CoreWindow"
            ),
            "\(other) not protected"
        )
    }
    try check(
        ProtectedShellClassifier.isSystemOverlay(
            processName: "explorer",
            windowClass: ProtectedShellClassifier.explorerIsland,
            coversMonitor: true
        ),
        "Windows 11 task switcher island"
    )
    try check(
        !ProtectedShellClassifier.isSystemOverlay(
            processName: "explorer",
            windowClass: ProtectedShellClassifier.explorerIsland,
            coversMonitor: false
        ),
        "small island stays local"
    )
    for host in ["SearchUI", "SearchApp", "SearchHost", "StartMenuExperienceHost"] {
        try check(
            ProtectedShellClassifier.isProtectedSurface(
                processName: host,
                windowClass: "InputSite",
                rootWindowClass: "View"
            ),
            "\(host) protected"
        )
    }
    try check(
        !ProtectedShellClassifier.isProtectedSurface(
            processName: "MySearchHost",
            windowClass: "Chrome_RenderWidgetHostHWND",
            rootWindowClass: "Windows.UI.Core.CoreWindow",
            rootProcessName: "MySearchHost"
        ),
        "similar search host is not protected"
    )
    try check(
        ProtectedShellClassifier.isTaskbarSurface(
            processName: "explorer",
            windowClass: "MSTaskListWClass",
            rootWindowClass: "Shell_TrayWnd"
        ),
        "primary taskbar"
    )
    try check(
        ProtectedShellClassifier.isTaskbarSurface(
            processName: "explorer",
            windowClass: "TaskListThumbnailWnd",
            rootWindowClass: "TaskListThumbnailWnd"
        ),
        "classic thumbnail"
    )
    try check(
        ProtectedShellClassifier.isProtectedSurface(
            processName: "explorer",
            windowClass: "Windows.UI.Composition.DesktopWindowContentBridge",
            rootWindowClass: ProtectedShellClassifier.explorerIsland
        ),
        "Windows 11 XAML preview"
    )
    try check(
        !ProtectedShellClassifier.isTaskbarSurface(
            processName: "explorer",
            windowClass: "DirectUIHWND",
            rootWindowClass: "CabinetWClass"
        ),
        "ordinary Explorer"
    )
    try check(
        ProtectedShellClassifier.isProtectedSurface(
            processName: "explorer",
            windowClass: "#32768",
            rootWindowClass: "#32768",
            startMenuVisible: true
        ),
        "stacked Start context menu"
    )
    try check(
        !ProtectedShellClassifier.isProtectedSurface(
            processName: "ThirdPartyApp",
            windowClass: "#32768",
            rootWindowClass: "#32768",
            startMenuVisible: true
        ),
        "third-party popup"
    )
    try check(
        ProtectedShellClassifier.isProtectedSurface(
            processName: "explorer",
            windowClass: "#32768",
            rootWindowClass: "#32768",
            taskbarMenu: true
        ),
        "taskbar classic menu"
    )
    try check(
        !ProtectedShellClassifier.isProtectedSurface(
            processName: "explorer",
            windowClass: "#32768",
            rootWindowClass: "#32768"
        ),
        "standalone Explorer context menu"
    )
    try check(
        ProtectedShellClassifier.isProtectedSurface(
            processName: "Widget",
            windowClass: "Child",
            rootWindowClass: "#32768",
            startMenuVisible: true,
            rootProcessName: "explorer"
        ),
        "child inside Explorer popup"
    )
    for cls in [
        "Microsoft.IME.CandidateWindow.View",
        "Microsoft.IME.UIManager.CandidateWindow.Host",
        "MSCandUIWindow_Candidate"
    ] {
        try check(
            ProtectedShellClassifier.isProtectedSurface(
                processName: "",
                windowClass: cls,
                rootWindowClass: cls
            ),
            "IME candidate \(cls)"
        )
    }
    try check(
        !ProtectedShellClassifier.isProtectedSurface(
            processName: "Editor",
            windowClass: "Edit",
            rootWindowClass: "Editor"
        ),
        "ordinary editor"
    )
    try check(
        ProtectedShellClassifier.isProtectedSurface(
            processName: "Taskmgr",
            windowClass: "TaskManagerWindow",
            rootWindowClass: "TaskManagerWindow"
        ),
        "task manager protected"
    )
    try check(
        ProtectedShellClassifier.isProtectedSurface(
            processName: "explorer",
            windowClass: "OpenWithDialog",
            rootWindowClass: "#32770"
        ),
        "Open With dialog"
    )
}

func testSystemCursorAndSnapshot() throws {
    try checkEqual(
        SystemCursorScale.resolveCanvasSize(cursorSize: 1, systemDpi: 96),
        32,
        "100 percent scale"
    )
    try checkEqual(
        SystemCursorScale.resolveCanvasSize(cursorSize: 1, systemDpi: 144),
        48,
        "150 percent scale"
    )
    try checkEqual(
        SystemCursorScale.resolveCanvasSize(cursorSize: 0.5, systemDpi: 144),
        24,
        "small cursor"
    )
    try checkEqual(
        SystemCursorScale.resolveCanvasSize(cursorSize: 3, systemDpi: 192),
        192,
        "large cursor"
    )
    let snapshot = CursorSnapshot(
        screenX: 10,
        screenY: 20,
        state: .help,
        isVisible: true,
        isLeftButtonDown: false,
        isRightButtonDown: false,
        handle: 123,
        isMiddleButtonDown: true
    )
    try checkEqual(snapshot.state, .help, "snapshot state")
    try check(snapshot.isMiddleButtonDown, "snapshot middle button")
}
