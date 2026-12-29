import CoreGraphics
import CoreText
import Foundation
import ImageIO
import MorphCursorCore
import MorphCursorRendering

enum RenderingTestFailure: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        switch self {
        case .failed(let message):
            return message
        }
    }
}

struct RenderResult {
    let image: CGImage
    let pixels: [UInt8]
    let width: Int
    let height: Int
    let nonTransparentPixels: Int
    let checksum: UInt64

    var cornerAlphas: [UInt8] {
        func alpha(x: Int, y: Int) -> UInt8 {
            pixels[(y * width + x) * 4 + 3]
        }
        return [
            alpha(x: 0, y: 0),
            alpha(x: width - 1, y: 0),
            alpha(x: 0, y: height - 1),
            alpha(x: width - 1, y: height - 1)
        ]
    }
}

func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw RenderingTestFailure.failed(message)
    }
}

func render(
    _ surface: CursorSurface,
    width: Int = 256,
    height: Int = 256,
    background: (CGFloat, CGFloat, CGFloat, CGFloat)? = nil
) -> RenderResult {
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    var renderedImage: CGImage!
    pixels.withUnsafeMutableBytes { rawBuffer in
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: rawBuffer.baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            fatalError("Unable to create bitmap context")
        }
        if let background {
            context.setFillColor(CGColor(
                red: background.0,
                green: background.1,
                blue: background.2,
                alpha: background.3
            ))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        surface.render(
            in: context,
            canvasSize: CGSize(width: width, height: height)
        )
        renderedImage = context.makeImage()
    }

    var nonTransparent = 0
    var checksum: UInt64 = 14_695_981_039_346_656_037
    for index in stride(from: 0, to: pixels.count, by: 4) {
        if pixels[index + 3] > 3 {
            nonTransparent += 1
        }
        for byte in pixels[index..<(index + 4)] {
            checksum ^= UInt64(byte)
            checksum &*= 1_099_511_628_211
        }
    }
    return RenderResult(
        image: renderedImage,
        pixels: pixels,
        width: width,
        height: height,
        nonTransparentPixels: nonTransparent,
        checksum: checksum
    )
}

func settle(
    _ surface: CursorSurface,
    state: CursorState,
    settings: CursorSettings,
    position: CGPoint = CGPoint(x: 128, y: 128),
    steps: Int = 12,
    delta: Double = 0.03,
    leftPressed: Bool = false,
    rightPressed: Bool = false,
    middlePressed: Bool = false
) {
    for _ in 0..<steps {
        surface.updateCursor(
            at: position,
            state: state,
            leftPressed: leftPressed,
            rightPressed: rightPressed,
            middlePressed: middlePressed,
            deltaSeconds: delta,
            velocity: .zero,
            framesPerSecond: 60,
            updateMilliseconds: 0.2
        )
    }
}

func savePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        "public.png" as CFString,
        1,
        nil
    ) else {
        throw RenderingTestFailure.failed("Unable to create PNG destination: \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw RenderingTestFailure.failed("Unable to write PNG: \(url.path)")
    }
}

func drawTopLeftText(
    _ text: String,
    in context: CGContext,
    topLeft: CGPoint,
    fontSize: CGFloat,
    color: CGColor
) {
    let font = CTFontCreateWithName("Helvetica Neue Medium" as CFString, fontSize, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
    ]
    let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: attributes)
    )
    var ascent: CGFloat = 0
    CTLineGetTypographicBounds(line, &ascent, nil, nil)
    context.saveGState()
    context.translateBy(x: topLeft.x, y: topLeft.y)
    context.scaleBy(x: 1, y: -1)
    context.textMatrix = .identity
    context.textPosition = CGPoint(x: 0, y: -ascent)
    CTLineDraw(line, context)
    context.restoreGState()
}

func makeContactSheet(
    title: String,
    cells: [(label: String, image: CGImage)],
    columns: Int,
    outputURL: URL
) throws {
    let padding: CGFloat = 18
    let headerHeight: CGFloat = 62
    let imageSize: CGFloat = 256
    let labelHeight: CGFloat = 34
    let cellWidth = imageSize + 16
    let cellHeight = imageSize + labelHeight + 12
    let rows = Int(ceil(Double(cells.count) / Double(columns)))
    let width = Int(padding * 2 + CGFloat(columns) * cellWidth + CGFloat(columns - 1) * padding)
    let height = Int(headerHeight + padding + CGFloat(rows) * cellHeight + CGFloat(rows - 1) * padding + padding)

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw RenderingTestFailure.failed("Unable to create contact sheet context")
    }
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    context.setFillColor(CGColor(red: 250 / 255, green: 249 / 255, blue: 245 / 255, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))

    let ink = CGColor(red: 37 / 255, green: 54 / 255, blue: 47 / 255, alpha: 1)
    let muted = CGColor(red: 104 / 255, green: 108 / 255, blue: 102 / 255, alpha: 1)
    drawTopLeftText(
        title,
        in: context,
        topLeft: CGPoint(x: padding + 4, y: 18),
        fontSize: 22,
        color: ink
    )
    drawTopLeftText(
        "MorphCursor v7.3.4 macOS renderer preview",
        in: context,
        topLeft: CGPoint(x: padding + 4, y: 44),
        fontSize: 12,
        color: muted
    )

    for (index, cell) in cells.enumerated() {
        let column = index % columns
        let row = index / columns
        let x = padding + CGFloat(column) * (cellWidth + padding)
        let y = headerHeight + padding + CGFloat(row) * (cellHeight + padding)
        let card = CGRect(x: x, y: y, width: cellWidth, height: cellHeight)
        let cardPath = CGPath(
            roundedRect: card,
            cornerWidth: 12,
            cornerHeight: 12,
            transform: nil
        )
        context.setFillColor(CGColor(red: 1, green: 254 / 255, blue: 251 / 255, alpha: 1))
        context.addPath(cardPath)
        context.fillPath()
        context.setStrokeColor(CGColor(red: 226 / 255, green: 224 / 255, blue: 217 / 255, alpha: 1))
        context.setLineWidth(1)
        context.addPath(cardPath)
        context.strokePath()

        let imageRect = CGRect(x: x + 8, y: y + 8, width: imageSize, height: imageSize)
        context.saveGState()
        context.translateBy(x: imageRect.minX, y: imageRect.minY + imageRect.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(cell.image, in: CGRect(origin: .zero, size: imageRect.size))
        context.restoreGState()

        drawTopLeftText(
            cell.label,
            in: context,
            topLeft: CGPoint(x: x + 12, y: y + imageSize + 17),
            fontSize: 13,
            color: ink
        )
    }

    guard let image = context.makeImage() else {
        throw RenderingTestFailure.failed("Unable to create contact sheet image")
    }
    try savePNG(image, to: outputURL)
}

func runPresetTests(outputDirectory: URL) throws {
    var cells: [(label: String, image: CGImage)] = []
    var checksums = Set<UInt64>()
    for preset in CursorPreset.allCases {
        let settings = PresetCatalog.create(preset)
        let surface = CursorSurface(settings: settings)
        settle(surface, state: .arrow, settings: settings)
        let result = render(surface)
        try require(
            result.nonTransparentPixels > 50,
            "Preset \(preset) rendered too few pixels: \(result.nonTransparentPixels)"
        )
        try require(
            result.cornerAlphas.allSatisfy({ $0 == 0 }),
            "Preset \(preset) leaked pixels into transparent corners"
        )
        checksums.insert(result.checksum)
        let filename = "preset-\(preset).png"
        try savePNG(result.image, to: outputDirectory.appendingPathComponent(filename))
        cells.append((label: "\(preset) · \(settings.baseStyle)", image: result.image))
    }
    try require(checksums.count == CursorPreset.allCases.count, "Presets did not render distinctly")
    try makeContactSheet(
        title: "Four presets",
        cells: cells,
        columns: 4,
        outputURL: outputDirectory.appendingPathComponent("presets.png")
    )
    print("[PASS] Four presets render distinctly and save PNG previews")
}

func runStateTests(outputDirectory: URL) throws {
    let baseSettings = PresetCatalog.create(.vibeMinimal)
    var cells: [(label: String, image: CGImage)] = []
    var checksums = Set<UInt64>()
    for state in CursorState.allCases {
        let surface = CursorSurface(settings: baseSettings)
        settle(surface, state: state, settings: baseSettings)
        let result = render(surface)
        try require(
            result.nonTransparentPixels > 20,
            "State \(state) rendered too few pixels: \(result.nonTransparentPixels)"
        )
        checksums.insert(result.checksum)
        try savePNG(
            result.image,
            to: outputDirectory.appendingPathComponent("state-\(state).png")
        )
        cells.append((label: state.rawValue, image: result.image))
    }
    var handSettings = baseSettings
    handSettings.linkStyle = .hand
    let handSurface = CursorSurface(settings: handSettings)
    settle(handSurface, state: .link, settings: handSettings)
    let handResult = render(handSurface)
    checksums.insert(handResult.checksum)
    try savePNG(
        handResult.image,
        to: outputDirectory.appendingPathComponent("state-Link-Hand.png")
    )
    cells.append((label: "Link · Hand", image: handResult.image))
    try require(checksums.count >= 12, "Too many cursor states rendered identically")
    try makeContactSheet(
        title: "Cursor states",
        cells: cells,
        columns: 4,
        outputURL: outputDirectory.appendingPathComponent("states.png")
    )
    print("[PASS] All \(CursorState.allCases.count) cursor states plus hand link render")
}

func runPressTests(outputDirectory: URL) throws {
    var cells: [(label: String, image: CGImage)] = []
    for preset in CursorPreset.allCases {
        let settings = PresetCatalog.create(preset)
        let idleSurface = CursorSurface(settings: settings)
        settle(idleSurface, state: .arrow, settings: settings)
        let idle = render(idleSurface)
        let buttons: [(String, Bool, Bool, Bool)] = [
            ("Left", true, false, false),
            ("Right", false, true, false),
            ("Middle", false, false, true)
        ]
        var rowImages: [RenderResult] = []
        for (label, left, right, middle) in buttons {
            let surface = CursorSurface(settings: settings)
            settle(surface, state: .arrow, settings: settings)
            for _ in 0..<8 {
                surface.updateCursor(
                    at: CGPoint(x: 128, y: 128),
                    state: .arrow,
                    leftPressed: left,
                    rightPressed: right,
                    middlePressed: middle,
                    deltaSeconds: 1.0 / 60.0,
                    velocity: .zero,
                    framesPerSecond: 60,
                    updateMilliseconds: 0.2
                )
            }
            let pressed = render(surface)
            try require(
                pressed.checksum != idle.checksum,
                "\(preset) \(label) press did not change the rendered frame"
            )
            rowImages.append(pressed)
            cells.append((label: "\(preset) · \(label) press", image: pressed.image))
            if label == "Left" {
                for _ in 0..<2 {
                    surface.updateCursor(
                        at: CGPoint(x: 128, y: 128),
                        state: .arrow,
                        leftPressed: false,
                        rightPressed: false,
                        middlePressed: false,
                        deltaSeconds: 1.0 / 60.0,
                        velocity: .zero,
                        framesPerSecond: 60,
                        updateMilliseconds: 0.2
                    )
                }
                let release = render(surface)
                try require(
                    release.checksum != idle.checksum,
                    "\(preset) release did not keep rebound motion visible"
                )
                cells.append((label: "\(preset) · Left release rebound", image: release.image))
            }
        }
        try savePNG(
            rowImages[0].image,
            to: outputDirectory.appendingPathComponent("press-\(preset)-left.png")
        )
    }
    try makeContactSheet(
        title: "Button feedback",
        cells: cells,
        columns: 4,
        outputURL: outputDirectory.appendingPathComponent("press.png")
    )
    print("[PASS] Per-button press and release rebound render for all presets")
}

func runTransitionTests(outputDirectory: URL) throws {
    let baseSettings = PresetCatalog.create(.vibeMinimal)
    let cases: [(String, CursorState, CursorState, LinkCursorStyle)] = [
        ("Arrow → Link", .arrow, .link, .circle),
        ("Link → Text", .link, .text, .circle),
        ("Hand → Text", .link, .text, .hand),
        ("Arrow → Crosshair", .arrow, .crosshair, .circle),
        ("Arrow → Forbidden", .arrow, .forbidden, .circle),
        ("Link → Crosshair", .link, .crosshair, .circle),
        ("Crosshair → Forbidden", .crosshair, .forbidden, .circle),
        ("Wait → AppStarting", .wait, .appStarting, .circle),
        ("Resize H → Resize V", .resizeHorizontal, .resizeVertical, .circle),
        ("Arrow → AppStarting", .arrow, .appStarting, .circle),
        ("Arrow → Help", .arrow, .help, .circle),
        ("Link → Forbidden", .link, .forbidden, .circle)
    ]
    var cells: [(label: String, image: CGImage)] = []
    for (label, from, to, linkStyle) in cases {
        var settings = baseSettings
        settings.linkStyle = linkStyle
        let surface = CursorSurface(settings: settings)
        settle(surface, state: from, settings: settings)
        surface.updateCursor(
            at: CGPoint(x: 128, y: 128),
            state: to,
            leftPressed: false,
            rightPressed: false,
            deltaSeconds: 0.03,
            velocity: .zero,
            framesPerSecond: 60,
            updateMilliseconds: 0.2
        )
        surface.updateCursor(
            at: CGPoint(x: 128, y: 128),
            state: to,
            leftPressed: false,
            rightPressed: false,
            deltaSeconds: 0.05,
            velocity: .zero,
            framesPerSecond: 60,
            updateMilliseconds: 0.2
        )
        try require(
            surface.transitionProgress > 0.05 && surface.transitionProgress < 0.95,
            "Transition \(label) did not remain mid-flight"
        )
        let result = render(surface)
        try require(
            result.nonTransparentPixels > 1,
            "Transition \(label) rendered empty"
        )
        cells.append((label: label, image: result.image))
        try savePNG(
            result.image,
            to: outputDirectory.appendingPathComponent("transition-\(label.replacingOccurrences(of: " → ", with: "-to-")).png")
        )
    }
    try makeContactSheet(
        title: "Semantic transitions",
        cells: cells,
        columns: 4,
        outputURL: outputDirectory.appendingPathComponent("transitions.png")
    )
    let reverseSurface = CursorSurface(settings: baseSettings)
    settle(reverseSurface, state: .arrow, settings: baseSettings)
    reverseSurface.updateCursor(
        at: CGPoint(x: 128, y: 128),
        state: .link,
        leftPressed: false,
        rightPressed: false,
        deltaSeconds: 0.03,
        velocity: .zero,
        framesPerSecond: 60,
        updateMilliseconds: 0.2
    )
    reverseSurface.updateCursor(
        at: CGPoint(x: 128, y: 128),
        state: .link,
        leftPressed: false,
        rightPressed: false,
        deltaSeconds: 0.05,
        velocity: .zero,
        framesPerSecond: 60,
        updateMilliseconds: 0.2
    )
    let progressBeforeReverse = reverseSurface.transitionProgress
    reverseSurface.updateCursor(
        at: CGPoint(x: 128, y: 128),
        state: .arrow,
        leftPressed: false,
        rightPressed: false,
        deltaSeconds: 0.01,
        velocity: .zero,
        framesPerSecond: 60,
        updateMilliseconds: 0.2
    )
    try require(
        reverseSurface.currentState == .arrow
            && reverseSurface.previousState == .link
            && reverseSurface.transitionProgress > 1 - progressBeforeReverse - 0.001,
        "Mid-flight state reversal did not continue from the current progress"
    )
    let reverseResult = render(reverseSurface)
    try require(
        reverseResult.nonTransparentPixels > 1,
        "Mid-flight reversed transition rendered empty"
    )
    print("[PASS] Semantic transitions remain mid-flight and render")
}

func runFinderTests(outputDirectory: URL) throws {
    var settings = PresetCatalog.create(.vibeMinimal)
    settings.finderZoom = 7
    settings.finderStars = true

    let restSurface = CursorSurface(settings: settings)
    settle(restSurface, state: .arrow, settings: settings)
    let restResult = render(restSurface)

    let finder = PointerFinder()
    let shakeSurface = CursorSurface(settings: settings)
    let dt = 1.0 / 120.0
    var previous = SIMD2<Double>.zero
    var latestFrame = FinderFrame.rest
    var shakeResult = restResult
    var retractResult = restResult
    var capturedShake = false
    for sample in 1...240 {
        let t = Double(sample) * dt
        let amplitude = 75 + 102 * min(max((t - 0.52) / 0.81, 0), 1)
        let phase = t * 10 * Double.pi
        let x = t < 2 ? sin(phase) * amplitude : 0
        let point = SIMD2<Double>(x, x * 0.15)
        let frame = finder.step(
            position: point,
            dt: dt,
            dpi: 1,
            settings: settings
        )
        latestFrame = frame
        let surfacePoint = CGPoint(
            x: 128 + CGFloat(point.x * 0.23),
            y: 128 + CGFloat(point.y * 0.36)
        )
        shakeSurface.setFinder(frame)
        shakeSurface.updateCursor(
            at: surfacePoint,
            state: .arrow,
            leftPressed: false,
            rightPressed: false,
            deltaSeconds: dt,
            velocity: (point - previous) * 120,
            framesPerSecond: 120,
            updateMilliseconds: 0.15
        )
        previous = point
        if t >= 1.5 && !capturedShake {
            capturedShake = true
            shakeResult = render(shakeSurface)
            try require(latestFrame.active, "PointerFinder did not activate during shake")
            try require(
                shakeSurface.visibleStarCount > 0,
                "Finder stars were not emitted during sustained shake"
            )
            try require(
                shakeResult.checksum != restResult.checksum,
                "Shake frame did not differ from rest"
            )
            try require(
                shakeResult.nonTransparentPixels > restResult.nonTransparentPixels * 2,
                "Shake frame did not grow visibly: \(shakeResult.nonTransparentPixels) vs \(restResult.nonTransparentPixels)"
            )
            try savePNG(
                shakeResult.image,
                to: outputDirectory.appendingPathComponent("finder-shake.png")
            )
        }
        if capturedShake {
            break
        }
    }
    try require(capturedShake, "Shake simulation never reached capture time")

    var retractTime = 0.0
    while retractTime < 0.08 {
        let frame = finder.step(
            position: previous,
            dt: dt,
            dpi: 1,
            settings: settings,
            pressed: true
        )
        shakeSurface.setFinder(frame)
        shakeSurface.updateCursor(
            at: CGPoint(x: 128, y: 128),
            state: .arrow,
            leftPressed: true,
            rightPressed: false,
            deltaSeconds: dt,
            velocity: .zero,
            framesPerSecond: 120,
            updateMilliseconds: 0.15
        )
        retractTime += dt
    }
    retractResult = render(shakeSurface)
    try require(
        retractResult.checksum != shakeResult.checksum,
        "Click interrupt did not change the finder frame"
    )
    try savePNG(
        retractResult.image,
        to: outputDirectory.appendingPathComponent("finder-retract.png")
    )
    try makeContactSheet(
        title: "Shake to find",
        cells: [
            ("Rest", restResult.image),
            ("Sustained shake + stars", shakeResult.image),
            ("Click retract", retractResult.image)
        ],
        columns: 3,
        outputURL: outputDirectory.appendingPathComponent("finder.png")
    )
    print("[PASS] Shake-to-find grows, emits stars, and retracts on click")
}

func runAppearanceAndDiagnosticsTests(outputDirectory: URL) throws {
    let base = PresetCatalog.create(.vibeMinimal)
    var modeCells: [(label: String, image: CGImage)] = []
    var modeChecksums = Set<UInt64>()
    for mode in CursorColorMode.allCases {
        var settings = base
        settings.colorMode = mode
        settings.strokeWidth = 2.2
        let surface = CursorSurface(settings: settings)
        settle(surface, state: .arrow, settings: settings)
        let result = render(surface)
        modeChecksums.insert(result.checksum)
        modeCells.append((label: mode.rawValue, image: result.image))
        try savePNG(
            result.image,
            to: outputDirectory.appendingPathComponent("color-\(mode).png")
        )
    }
    try require(
        modeChecksums.count == CursorColorMode.allCases.count,
        "Color modes did not produce distinct output"
    )
    var alphaSettings = base
    alphaSettings.accentColor = "#8092B4A0"
    alphaSettings.strokeWidth = 2.2
    let alphaSurface = CursorSurface(settings: alphaSettings)
    settle(alphaSurface, state: .arrow, settings: alphaSettings)
    let alphaResult = render(alphaSurface)
    try require(
        alphaResult.nonTransparentPixels > 50,
        "Alpha fill rendered too few pixels"
    )
    try require(
        alphaResult.pixels.enumerated().contains(where: { index, value in
            index % 4 == 3 && value > 0 && value < 240
        }),
        "Alpha fill was not preserved"
    )
    modeCells.append((label: "Alpha fill #8092B4A0", image: alphaResult.image))
    try savePNG(
        alphaResult.image,
        to: outputDirectory.appendingPathComponent("color-alpha.png")
    )
    try makeContactSheet(
        title: "Color modes",
        cells: modeCells,
        columns: 3,
        outputURL: outputDirectory.appendingPathComponent("color-modes.png")
    )

    var diagnosticsSettings = base
    diagnosticsSettings.showDiagnostics = true
    let diagnosticsSurface = CursorSurface(settings: diagnosticsSettings)
    settle(diagnosticsSurface, state: .link, settings: diagnosticsSettings)
    let diagnostics = render(diagnosticsSurface)
    try require(
        diagnostics.nonTransparentPixels > 2_000,
        "Diagnostics overlay rendered too few pixels"
    )
    try savePNG(
        diagnostics.image,
        to: outputDirectory.appendingPathComponent("diagnostics.png")
    )
    print("[PASS] Five color modes, alpha fill, and diagnostics overlay render")
}

func runInertiaTests() throws {
    var settings = PresetCatalog.create(.vibeMinimal)
    settings.velocityStretchStrength = 5
    let restSurface = CursorSurface(settings: settings)
    settle(restSurface, state: .arrow, settings: settings)
    let rest = render(restSurface)

    let movingSurface = CursorSurface(settings: settings)
    settle(movingSurface, state: .arrow, settings: settings)
    for _ in 0..<8 {
        movingSurface.updateCursor(
            at: CGPoint(x: 128, y: 128),
            state: .arrow,
            leftPressed: false,
            rightPressed: false,
            deltaSeconds: 1.0 / 60.0,
            velocity: SIMD2<Double>(2500, 900),
            framesPerSecond: 60,
            updateMilliseconds: 0.2
        )
    }
    let moving = render(movingSurface)
    try require(
        moving.checksum != rest.checksum,
        "Velocity inertia did not deform the arrow"
    )
    try require(movingSurface.isAnimating, "Moving cursor should be animating")

    var dotSettings = PresetCatalog.create(.softDot)
    dotSettings.velocityStretchStrength = 5
    let dotRestSurface = CursorSurface(settings: dotSettings)
    settle(dotRestSurface, state: .arrow, settings: dotSettings)
    let dotRest = render(dotRestSurface)
    let dotMovingSurface = CursorSurface(settings: dotSettings)
    settle(dotMovingSurface, state: .arrow, settings: dotSettings)
    for _ in 0..<8 {
        dotMovingSurface.updateCursor(
            at: CGPoint(x: 128, y: 128),
            state: .arrow,
            leftPressed: false,
            rightPressed: false,
            deltaSeconds: 1.0 / 60.0,
            velocity: SIMD2<Double>(2500, 900),
            framesPerSecond: 60,
            updateMilliseconds: 0.2
        )
    }
    let dotMoving = render(dotMovingSurface)
    try require(
        dotMoving.checksum != dotRest.checksum,
        "Radial velocity stretch did not deform the soft dot"
    )
    print("[PASS] Anchored and radial inertia deform both arrow and dot")
}

func runResolvedStaticStateTest() throws {
    let settings = PresetCatalog.create(.vibeMinimal)
    let surface = CursorSurface(settings: settings)
    surface.resetNativeFrame(state: .move)
    surface.updateCursor(
        at: CGPoint(x: 128, y: 128),
        state: .move,
        leftPressed: false,
        rightPressed: false,
        deltaSeconds: 1.0 / 60.0,
        velocity: .zero,
        framesPerSecond: 60,
        updateMilliseconds: 0.2
    )
    try require(
        surface.currentState == .move
            && surface.previousState == .move
            && surface.transitionProgress == 1,
        "Resolved static screenshot state regressed to a transition from unknown"
    )
    let result = render(surface)
    try require(
        result.nonTransparentPixels > 20,
        "Resolved static screenshot mover rendered empty"
    )
    print("[PASS] Resolved static screenshot state keeps the rendered move cursor")
}

func runSharedCursorBitmapTests() throws {
    let settings = PresetCatalog.create(.vibeMinimal)
    var fingerprints = Set<UInt64>()
    for state in CursorState.allCases {
        guard let bitmap = SharedCursorBitmapRenderer.render(
            settings: settings,
            state: state
        ) else {
            throw RenderingTestFailure.failed(
                "Shared cursor bitmap failed for \(state)"
            )
        }
        try require(
            bitmap.pixelWidth > 0 && bitmap.pixelHeight > 0,
            "Shared cursor bitmap has invalid dimensions for \(state)"
        )
        try require(
            bitmap.pixelWidth * bitmap.pixelHeight * 4 == bitmap.premultipliedRGBA.count,
            "Shared cursor bitmap has invalid pixel payload for \(state)"
        )
        try require(
            bitmap.hotspotX >= 0 && bitmap.hotspotX <= bitmap.pointWidth
                && bitmap.hotspotY >= 0 && bitmap.hotspotY <= bitmap.pointHeight,
            "Shared cursor bitmap hotspot is out of bounds for \(state)"
        )
        try require(
            stride(
                from: 0,
                to: bitmap.premultipliedRGBA.count,
                by: 4
            ).contains {
                bitmap.premultipliedRGBA[$0 + 3] > 0
            },
            "Shared cursor bitmap is transparent for \(state)"
        )
        var checksum: UInt64 = 14_695_981_039_346_656_037
        for byte in bitmap.premultipliedRGBA {
            checksum ^= UInt64(byte)
            checksum &*= 1_099_511_628_211
        }
        fingerprints.insert(checksum)
    }
    try require(
        fingerprints.count >= 12,
        "Shared cursor bitmaps rendered too many identical states"
    )
    print("[PASS] Shared cursor bitmaps render every state with valid hotspots")
}

func runAllTests() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let outputDirectory = root.appendingPathComponent("dist/previews", isDirectory: true)
    try FileManager.default.createDirectory(
        at: outputDirectory,
        withIntermediateDirectories: true
    )
    print("Rendering previews to \(outputDirectory.path)")
    try runPresetTests(outputDirectory: outputDirectory)
    try runStateTests(outputDirectory: outputDirectory)
    try runPressTests(outputDirectory: outputDirectory)
    try runTransitionTests(outputDirectory: outputDirectory)
    try runFinderTests(outputDirectory: outputDirectory)
    try runAppearanceAndDiagnosticsTests(outputDirectory: outputDirectory)
    try runInertiaTests()
    try runResolvedStaticStateTest()
    try runSharedCursorBitmapTests()
    print("[PASS] Rendering test suite completed")
}

do {
    try runAllTests()
} catch {
    fputs("RenderingTests failed: \(error)\n", stderr)
    exit(1)
}
