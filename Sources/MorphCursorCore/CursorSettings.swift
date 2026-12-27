import Foundation

public struct CursorSettings: Equatable, Codable, Sendable {
    public var preset: CursorPreset
    public var baseStyle: CursorBaseStyle
    public var refreshRate: Int
    public var followFrequency: Double
    public var dampingRatio: Double
    public var cursorSize: Double
    public var accentColor: String
    public var outlineColor: String
    public var colorMode: CursorColorMode
    public var rightClickColor: String
    public var strokeWidth: Double
    public var linkStyle: LinkCursorStyle
    public var leftButtonAnimation: ButtonAnimation
    public var middleButtonAnimation: ButtonAnimation
    public var rightButtonAnimation: ButtonAnimation
    public var hideNativeCursor: Bool
    public var shellCursorFallback: Bool
    public var shellCursorAnimation: Bool
    public var pauseInFullscreen: Bool
    public var clickAnchorSnap: Bool
    public var finderEnabled: Bool
    public var finderInFullscreen: Bool
    public var finderZoom: Int
    public var finderStars: Bool
    public var finderElasticity: Int
    public var autoStart: Bool
    public var animationRevision: Int
    public var transitionSpeed: Double
    public var velocityStretchStrength: Double
    public var inertiaSpeed: Double
    public var releaseBounceEnergy: Double
    public var clickPulseDuration: Double
    public var clickPulseSize: Double
    public var glowStrength: Double
    public var showDiagnostics: Bool

    public init(
        preset: CursorPreset = .vibeMinimal,
        baseStyle: CursorBaseStyle = .chevron,
        refreshRate: Int = 144,
        followFrequency: Double = FollowProfile.balanced.frequency,
        dampingRatio: Double = FollowProfile.balanced.damping,
        cursorSize: Double = 1.0,
        accentColor: String = "#70F6D2",
        outlineColor: String = CursorColors.defaultOutline,
        colorMode: CursorColorMode = .original,
        rightClickColor: String = "#FF987A",
        strokeWidth: Double = 2.0,
        linkStyle: LinkCursorStyle = .circle,
        leftButtonAnimation: ButtonAnimation = .primary,
        middleButtonAnimation: ButtonAnimation = .squeeze,
        rightButtonAnimation: ButtonAnimation = .secondary,
        hideNativeCursor: Bool = true,
        shellCursorFallback: Bool = true,
        shellCursorAnimation: Bool = true,
        pauseInFullscreen: Bool = true,
        clickAnchorSnap: Bool = true,
        finderEnabled: Bool = true,
        finderInFullscreen: Bool = false,
        finderZoom: Int = 7,
        finderStars: Bool = true,
        finderElasticity: Int = 2,
        autoStart: Bool = false,
        animationRevision: Int = 3,
        transitionSpeed: Double = 14,
        velocityStretchStrength: Double = 0.28,
        inertiaSpeed: Double = 12,
        releaseBounceEnergy: Double = 1,
        clickPulseDuration: Double = 0.42,
        clickPulseSize: Double = 32,
        glowStrength: Double = 0,
        showDiagnostics: Bool = false
    ) {
        self.preset = preset
        self.baseStyle = baseStyle
        self.refreshRate = refreshRate
        self.followFrequency = followFrequency
        self.dampingRatio = dampingRatio
        self.cursorSize = cursorSize
        self.accentColor = accentColor
        self.outlineColor = outlineColor
        self.colorMode = colorMode
        self.rightClickColor = rightClickColor
        self.strokeWidth = strokeWidth
        self.linkStyle = linkStyle
        self.leftButtonAnimation = leftButtonAnimation
        self.middleButtonAnimation = middleButtonAnimation
        self.rightButtonAnimation = rightButtonAnimation
        self.hideNativeCursor = hideNativeCursor
        self.shellCursorFallback = shellCursorFallback
        self.shellCursorAnimation = shellCursorAnimation
        self.pauseInFullscreen = pauseInFullscreen
        self.clickAnchorSnap = clickAnchorSnap
        self.finderEnabled = finderEnabled
        self.finderInFullscreen = finderInFullscreen
        self.finderZoom = finderZoom
        self.finderStars = finderStars
        self.finderElasticity = finderElasticity
        self.autoStart = autoStart
        self.animationRevision = animationRevision
        self.transitionSpeed = transitionSpeed
        self.velocityStretchStrength = velocityStretchStrength
        self.inertiaSpeed = inertiaSpeed
        self.releaseBounceEnergy = releaseBounceEnergy
        self.clickPulseDuration = clickPulseDuration
        self.clickPulseSize = clickPulseSize
        self.glowStrength = glowStrength
        self.showDiagnostics = showDiagnostics
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        preset = try Self.decodeEnum(.vibeMinimal, from: container, key: "preset")
        baseStyle = try Self.decodeEnum(.chevron, from: container, key: "baseStyle")
        refreshRate = try decodeValue(Int.self, from: container, key: "refreshRate", fallback: 144)
        followFrequency = try decodeValue(
            Double.self,
            from: container,
            key: "followFrequency",
            fallback: FollowProfile.balanced.frequency
        )
        dampingRatio = try decodeValue(
            Double.self,
            from: container,
            key: "dampingRatio",
            fallback: FollowProfile.balanced.damping
        )
        cursorSize = try decodeValue(Double.self, from: container, key: "cursorSize", fallback: 1.0)
        accentColor = try decodeValue(
            String.self,
            from: container,
            key: "accentColor",
            fallback: "#70F6D2"
        )
        outlineColor = try decodeValue(
            String.self,
            from: container,
            key: "outlineColor",
            fallback: CursorColors.defaultOutline
        )
        colorMode = try Self.decodeEnum(.original, from: container, key: "colorMode")
        rightClickColor = try decodeValue(
            String.self,
            from: container,
            key: "rightClickColor",
            fallback: "#FF987A"
        )
        strokeWidth = try decodeValue(Double.self, from: container, key: "strokeWidth", fallback: 2.0)
        linkStyle = try Self.decodeEnum(.circle, from: container, key: "linkStyle")
        leftButtonAnimation = try Self.decodeEnum(.primary, from: container, key: "leftButtonAnimation")
        middleButtonAnimation = try Self.decodeEnum(.squeeze, from: container, key: "middleButtonAnimation")
        rightButtonAnimation = try Self.decodeEnum(.secondary, from: container, key: "rightButtonAnimation")
        hideNativeCursor = try decodeValue(Bool.self, from: container, key: "hideNativeCursor", fallback: true)
        shellCursorFallback = try decodeValue(
            Bool.self,
            from: container,
            key: "shellCursorFallback",
            fallback: true
        )
        shellCursorAnimation = try decodeValue(
            Bool.self,
            from: container,
            key: "shellCursorAnimation",
            fallback: true
        )
        pauseInFullscreen = try decodeValue(
            Bool.self,
            from: container,
            key: "pauseInFullscreen",
            fallback: true
        )
        clickAnchorSnap = try decodeValue(
            Bool.self,
            from: container,
            key: "clickAnchorSnap",
            fallback: true
        )
        finderEnabled = try decodeValue(Bool.self, from: container, key: "finderEnabled", fallback: true)
        finderInFullscreen = try decodeValue(
            Bool.self,
            from: container,
            key: "finderInFullscreen",
            fallback: false
        )
        finderZoom = try decodeValue(Int.self, from: container, key: "finderZoom", fallback: 7)
        finderStars = try decodeValue(Bool.self, from: container, key: "finderStars", fallback: true)
        finderElasticity = try decodeValue(Int.self, from: container, key: "finderElasticity", fallback: 2)
        autoStart = try decodeValue(Bool.self, from: container, key: "autoStart", fallback: false)
        animationRevision = try decodeValue(Int.self, from: container, key: "animationRevision", fallback: 3)
        transitionSpeed = try decodeValue(Double.self, from: container, key: "transitionSpeed", fallback: 14)
        velocityStretchStrength = try decodeValue(
            Double.self,
            from: container,
            key: "velocityStretchStrength",
            fallback: 0.28
        )
        inertiaSpeed = try decodeValue(Double.self, from: container, key: "inertiaSpeed", fallback: 12)
        releaseBounceEnergy = try decodeValue(
            Double.self,
            from: container,
            key: "releaseBounceEnergy",
            fallback: 1
        )
        clickPulseDuration = try decodeValue(
            Double.self,
            from: container,
            key: "clickPulseDuration",
            fallback: 0.42
        )
        clickPulseSize = try decodeValue(
            Double.self,
            from: container,
            key: "clickPulseSize",
            fallback: 32
        )
        glowStrength = try decodeValue(Double.self, from: container, key: "glowStrength", fallback: 0)
        showDiagnostics = try decodeValue(Bool.self, from: container, key: "showDiagnostics", fallback: false)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(preset, forKey: DynamicCodingKey("preset"))
        try container.encode(baseStyle, forKey: DynamicCodingKey("baseStyle"))
        try container.encode(refreshRate, forKey: DynamicCodingKey("refreshRate"))
        try container.encode(followFrequency, forKey: DynamicCodingKey("followFrequency"))
        try container.encode(dampingRatio, forKey: DynamicCodingKey("dampingRatio"))
        try container.encode(cursorSize, forKey: DynamicCodingKey("cursorSize"))
        try container.encode(accentColor, forKey: DynamicCodingKey("accentColor"))
        try container.encode(outlineColor, forKey: DynamicCodingKey("outlineColor"))
        try container.encode(colorMode, forKey: DynamicCodingKey("colorMode"))
        try container.encode(rightClickColor, forKey: DynamicCodingKey("rightClickColor"))
        try container.encode(strokeWidth, forKey: DynamicCodingKey("strokeWidth"))
        try container.encode(linkStyle, forKey: DynamicCodingKey("linkStyle"))
        try container.encode(leftButtonAnimation, forKey: DynamicCodingKey("leftButtonAnimation"))
        try container.encode(middleButtonAnimation, forKey: DynamicCodingKey("middleButtonAnimation"))
        try container.encode(rightButtonAnimation, forKey: DynamicCodingKey("rightButtonAnimation"))
        try container.encode(hideNativeCursor, forKey: DynamicCodingKey("hideNativeCursor"))
        try container.encode(shellCursorFallback, forKey: DynamicCodingKey("shellCursorFallback"))
        try container.encode(shellCursorAnimation, forKey: DynamicCodingKey("shellCursorAnimation"))
        try container.encode(pauseInFullscreen, forKey: DynamicCodingKey("pauseInFullscreen"))
        try container.encode(clickAnchorSnap, forKey: DynamicCodingKey("clickAnchorSnap"))
        try container.encode(finderEnabled, forKey: DynamicCodingKey("finderEnabled"))
        try container.encode(finderInFullscreen, forKey: DynamicCodingKey("finderInFullscreen"))
        try container.encode(finderZoom, forKey: DynamicCodingKey("finderZoom"))
        try container.encode(finderStars, forKey: DynamicCodingKey("finderStars"))
        try container.encode(finderElasticity, forKey: DynamicCodingKey("finderElasticity"))
        try container.encode(autoStart, forKey: DynamicCodingKey("autoStart"))
        try container.encode(animationRevision, forKey: DynamicCodingKey("animationRevision"))
        try container.encode(transitionSpeed, forKey: DynamicCodingKey("transitionSpeed"))
        try container.encode(velocityStretchStrength, forKey: DynamicCodingKey("velocityStretchStrength"))
        try container.encode(inertiaSpeed, forKey: DynamicCodingKey("inertiaSpeed"))
        try container.encode(releaseBounceEnergy, forKey: DynamicCodingKey("releaseBounceEnergy"))
        try container.encode(clickPulseDuration, forKey: DynamicCodingKey("clickPulseDuration"))
        try container.encode(clickPulseSize, forKey: DynamicCodingKey("clickPulseSize"))
        try container.encode(glowStrength, forKey: DynamicCodingKey("glowStrength"))
        try container.encode(showDiagnostics, forKey: DynamicCodingKey("showDiagnostics"))
    }

    public func normalize() -> CursorSettings {
        let motion = FollowProfile.fromFrequency(followFrequency)
        let migratedSize: Double
        if preset == .softDot && animationRevision < 3 && abs(cursorSize - 0.78) < 0.0001 {
            migratedSize = 0.94
        } else {
            migratedSize = cursorSize
        }
        let normalizedAccent = CursorSettings.isHexColor(accentColor) ? accentColor : "#70F6D2"
        let normalizedOutline = CursorSettings.isHexColor(outlineColor)
            && !CursorColors.bothTransparent(fill: accentColor, outline: outlineColor)
            ? outlineColor
            : CursorColors.defaultOutline
        let normalizedBounce = releaseBounceEnergy.isFinite
            ? clamp(releaseBounceEnergy, 0, 4)
            : 1
        return CursorSettings(
            preset: preset,
            baseStyle: baseStyle,
            refreshRate: clamp(refreshRate, 30, 240),
            followFrequency: motion.frequency,
            dampingRatio: motion.damping,
            cursorSize: clamp(migratedSize, 0.5, 3.0),
            accentColor: normalizedAccent,
            outlineColor: normalizedOutline,
            colorMode: colorMode,
            rightClickColor: CursorSettings.isHexColor(rightClickColor) ? rightClickColor : "#FF987A",
            strokeWidth: clamp(strokeWidth, 0.8, 4.0),
            linkStyle: linkStyle,
            leftButtonAnimation: leftButtonAnimation,
            middleButtonAnimation: middleButtonAnimation,
            rightButtonAnimation: rightButtonAnimation,
            hideNativeCursor: hideNativeCursor,
            shellCursorFallback: shellCursorFallback,
            shellCursorAnimation: shellCursorAnimation,
            pauseInFullscreen: pauseInFullscreen,
            clickAnchorSnap: clickAnchorSnap,
            finderEnabled: finderEnabled,
            finderInFullscreen: finderInFullscreen,
            finderZoom: clamp(finderZoom, 2, 7),
            finderStars: finderStars,
            finderElasticity: clamp(finderElasticity, 1, 3),
            autoStart: autoStart,
            animationRevision: max(animationRevision, 3),
            transitionSpeed: clamp(transitionSpeed, 1, 30),
            velocityStretchStrength: clamp(velocityStretchStrength, 0, 5.0),
            inertiaSpeed: clamp(inertiaSpeed, 1, 30),
            releaseBounceEnergy: normalizedBounce,
            clickPulseDuration: clamp(clickPulseDuration, 0.1, 1.2),
            clickPulseSize: clamp(clickPulseSize, 10, 64),
            glowStrength: clamp(glowStrength, 0, 2),
            showDiagnostics: showDiagnostics
        )
    }

    public func normalized() -> CursorSettings {
        normalize()
    }

    public static func isHexColor(_ value: String?) -> Bool {
        guard let value else {
            return false
        }
        guard value.count == 7 || value.count == 9, value.first == "#" else {
            return false
        }
        return value.dropFirst().unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57)
                || (scalar.value >= 65 && scalar.value <= 70)
                || (scalar.value >= 97 && scalar.value <= 102)
        }
    }

    private static func decodeEnum<T>(
        _ fallback: T,
        from container: KeyedDecodingContainer<DynamicCodingKey>,
        key name: String
    ) throws -> T where T: RawRepresentable & CaseIterable, T.RawValue == String {
        guard let key = findCodingKey(name, in: container.allKeys) else {
            return fallback
        }
        guard try !container.decodeNil(forKey: key) else {
            return fallback
        }
        if let raw = try? container.decode(String.self, forKey: key) {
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
        if let number = try? container.decode(Int.self, forKey: key) {
            let cases = Array(T.allCases)
            if cases.indices.contains(number) {
                return cases[number]
            }
        }
        return fallback
    }
}

private func clamp<T: Comparable>(_ value: T, _ lower: T, _ upper: T) -> T {
    if value < lower {
        return lower
    }
    if value > upper {
        return upper
    }
    return value
}
