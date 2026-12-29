import AppKit
import CoreGraphics
import CryptoKit
import Darwin
import Foundation
import MorphCursorCore

public struct CursorSnapshot: Equatable, Sendable {
    public var location: CGPoint
    public var state: CursorState
    public var isVisible: Bool
    public var leftButtonDown: Bool
    public var rightButtonDown: Bool
    public var middleButtonDown: Bool
    public var cursorFingerprint: String?
    public var cursorHotspot: CGPoint?

    public init(
        location: CGPoint = .zero,
        state: CursorState = .unknown,
        isVisible: Bool = true,
        leftButtonDown: Bool = false,
        rightButtonDown: Bool = false,
        middleButtonDown: Bool = false,
        cursorFingerprint: String? = nil,
        cursorHotspot: CGPoint? = nil
    ) {
        self.location = location
        self.state = state
        self.isVisible = isVisible
        self.leftButtonDown = leftButtonDown
        self.rightButtonDown = rightButtonDown
        self.middleButtonDown = middleButtonDown
        self.cursorFingerprint = cursorFingerprint
        self.cursorHotspot = cursorHotspot
    }
}

enum CursorVisibilitySPI {
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias SetConnectionPropertyFn = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
    private typealias CursorVisibleFn = @convention(c) () -> boolean_t

    private static let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)
    private static let skyLightHandle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        RTLD_LAZY
    )

    private static let mainConnection: MainConnectionFn? = resolve("CGSMainConnectionID")
        .map { unsafeBitCast($0, to: MainConnectionFn.self) }
    private static let setConnectionProperty: SetConnectionPropertyFn? = resolve("CGSSetConnectionProperty")
        .map { unsafeBitCast($0, to: SetConnectionPropertyFn.self) }
    private static let cursorVisible: CursorVisibleFn? = resolve("CGCursorIsVisible")
        .map { unsafeBitCast($0, to: CursorVisibleFn.self) }

    static var isBackgroundCursorControlAvailable: Bool {
        mainConnection != nil && setConnectionProperty != nil
    }

    static func isVisible() -> Bool? {
        guard let cursorVisible else {
            return nil
        }
        return cursorVisible() != 0
    }

    @discardableResult
    static func setBackgroundCursorChangesEnabled(_ enabled: Bool) -> Bool {
        guard let mainConnection, let setConnectionProperty else {
            return false
        }
        let connection = mainConnection()
        let value: CFTypeRef = enabled ? kCFBooleanTrue : kCFBooleanFalse
        return setConnectionProperty(
            connection,
            connection,
            "SetsCursorInBackground" as CFString,
            value
        ) == 0
    }

    private static func resolve(_ name: String) -> UnsafeMutableRawPointer? {
        if let symbol = dlsym(defaultHandle, name) {
            return symbol
        }
        if let skyLightHandle, let symbol = dlsym(skyLightHandle, name) {
            return symbol
        }
        return nil
    }
}

struct CursorDetection: Equatable {
    let state: CursorState
    let fingerprint: String?
    var hotspot: CGPoint?
}

public final class CursorStateDetector {
    private let lock = NSLock()
    private let minimumRefreshInterval: TimeInterval
    private var fingerprints: [String: CursorState] = [:]
    private var cachedDetection: CursorDetection?
    private var cachedAt: TimeInterval = -.infinity
    private var lastKnownState: CursorState = .arrow

    public init(minimumRefreshInterval: TimeInterval = 1.0 / 20.0) {
        self.minimumRefreshInterval = max(0, minimumRefreshInterval)
        _ = NSApplication.shared
        buildFingerprintMap()
    }

    public func detectState(forceRefresh: Bool = false) -> CursorState {
        detect(forceRefresh: forceRefresh).state
    }

    public func currentFingerprint(forceRefresh: Bool = false) -> String? {
        detect(forceRefresh: forceRefresh).fingerprint
    }

    public func resetCache() {
        lock.lock()
        cachedDetection = nil
        cachedAt = -.infinity
        lock.unlock()
    }

    func detect(forceRefresh: Bool = false) -> CursorDetection {
        lock.lock()
        defer { lock.unlock() }

        let now = ProcessInfo.processInfo.systemUptime
        if !forceRefresh, let cachedDetection, now - cachedAt < minimumRefreshInterval {
            return cachedDetection
        }

        let detection = uncachedDetection()
        if detection.state != .unknown {
            lastKnownState = detection.state
        }
        cachedDetection = detection
        cachedAt = now
        return detection
    }

    private func uncachedDetection() -> CursorDetection {
        guard let cursor = Self.systemCursor() else {
            return CursorDetection(state: lastKnownState, fingerprint: nil)
        }
        guard let fingerprint = Self.fingerprint(of: cursor) else {
            return CursorDetection(state: lastKnownState, fingerprint: nil)
        }
        return CursorDetection(
            state: fingerprints[fingerprint] ?? .unknown,
            fingerprint: fingerprint,
            hotspot: cursor.hotSpot
        )
    }

    private func buildFingerprintMap() {
        register(.arrow, as: .arrow)
        register(.crosshair, as: .crosshair)
        register(.disappearingItem, as: .unknown)
        register(.operationNotAllowed, as: .forbidden)
        register(.dragLink, as: .link)
        register(.dragCopy, as: .unknown)
        register(.contextualMenu, as: .arrow)
        register(.pointingHand, as: .link)
        register(.closedHand, as: .move)
        register(.openHand, as: .move)
        register(.iBeam, as: .text)
        register(.iBeamCursorForVerticalLayout, as: .text)
        register(.resizeLeftRight, as: .resizeHorizontal)
        register(.resizeUpDown, as: .resizeVertical)
        register(.resizeLeft, as: .resizeHorizontal)
        register(.resizeRight, as: .resizeHorizontal)
        register(.resizeUp, as: .resizeVertical)
        register(.resizeDown, as: .resizeVertical)

        if #available(macOS 15.0, *) {
            register(.zoomIn, as: .unknown)
            register(.zoomOut, as: .unknown)
            register(.columnResize, as: .resizeHorizontal)
            register(.rowResize, as: .resizeVertical)
            register(.frameResize(position: .top, directions: .all), as: .resizeVertical)
            register(.frameResize(position: .bottom, directions: .all), as: .resizeVertical)
            register(.frameResize(position: .left, directions: .all), as: .resizeHorizontal)
            register(.frameResize(position: .right, directions: .all), as: .resizeHorizontal)
            register(.frameResize(position: .topLeft, directions: .all), as: .resizeDiagonalDown)
            register(.frameResize(position: .bottomRight, directions: .all), as: .resizeDiagonalDown)
            register(.frameResize(position: .topRight, directions: .all), as: .resizeDiagonalUp)
            register(.frameResize(position: .bottomLeft, directions: .all), as: .resizeDiagonalUp)
        }
    }

    private func register(_ cursor: NSCursor, as state: CursorState) {
        guard let fingerprint = Self.fingerprint(of: cursor) else {
            return
        }
        fingerprints[fingerprint] = state
    }

    private static func systemCursor() -> NSCursor? {
        if let cursor = NSCursor.currentSystem {
            return cursor
        }
        let selector = Selector(("currentSystemCursor"))
        guard NSCursor.responds(to: selector), let value = NSCursor.perform(selector) else {
            return nil
        }
        return value.takeUnretainedValue() as? NSCursor
    }

    static func fingerprint(of cursor: NSCursor) -> String? {
        guard let representation = representation(of: cursor) else { return nil }
        return fingerprint(of: representation)
    }

    private static func representation(of cursor: NSCursor) -> NSBitmapImageRep? {
        let image = cursor.image
        let bitmapRepresentations = image.representations.compactMap { $0 as? NSBitmapImageRep }
        if let representation = bitmapRepresentations.min(by: {
            $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh
        }) {
            return representation
        }
        guard let imageRef = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: imageRef)
    }

    static func fingerprint(of representation: NSBitmapImageRep) -> String? {
        imageSample(of: representation)?.fingerprint
    }

    func observe(_ cursor: NSCursor) -> (fingerprint: String, state: CursorState, hasPixels: Bool)? {
        guard let bitmap = Self.representation(of: cursor),
              let sample = Self.imageSample(of: bitmap) else { return nil }
        return (sample.fingerprint, fingerprints[sample.fingerprint] ?? .unknown, sample.hasPixels)
    }

    private static func imageSample(of representation: NSBitmapImageRep) -> (fingerprint: String, hasPixels: Bool)? {
        let width = representation.pixelsWide
        let height = representation.pixelsHigh
        guard (1...1024).contains(width), (1...1024).contains(height), let imageRef = representation.cgImage else {
            return nil
        }

        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue

        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return false
            }
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(imageRef, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else {
            return nil
        }

        var hasher = SHA256()
        hasher.update(data: Data(pixels))
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        let hasPixels = stride(from: 3, to: pixels.count, by: 4).contains { pixels[$0] > 0 }
        return ("\(width)x\(height):\(digest)", hasPixels)
    }
}

public final class CursorTracker {
    public let stateDetector: CursorStateDetector

    private let lock = NSLock()
    private var globalMonitors: [Any] = []
    private var localMonitors: [Any] = []
    private var observedButtons: [MouseButton: Bool] = [:]
    private var monitoring = false

    public init(
        stateDetector: CursorStateDetector = CursorStateDetector(),
        installsButtonMonitors: Bool = true
    ) {
        self.stateDetector = stateDetector
        if installsButtonMonitors {
            start()
        }
    }

    deinit {
        stop()
    }

    public func start() {
        lock.lock()
        guard !monitoring else {
            lock.unlock()
            return
        }
        monitoring = true
        lock.unlock()

        let mask: NSEvent.EventTypeMask = [
            .leftMouseDown, .leftMouseUp,
            .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp
        ]

        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleButtonEvent(event)
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleButtonEvent(event)
            return event
        }

        lock.lock()
        if let global {
            globalMonitors.append(global)
        }
        if let local {
            localMonitors.append(local)
        }
        lock.unlock()
    }

    public func stop() {
        lock.lock()
        monitoring = false
        let global = globalMonitors
        let local = localMonitors
        globalMonitors.removeAll()
        localMonitors.removeAll()
        lock.unlock()

        global.forEach(NSEvent.removeMonitor)
        local.forEach(NSEvent.removeMonitor)
    }

    public func snapshot(
        forceRefresh: Bool = false,
        includeVisibility: Bool = true
    ) -> CursorSnapshot {
        let detection = stateDetector.detect(forceRefresh: forceRefresh)
        let buttons = currentButtonStates()
        return CursorSnapshot(
            location: NSEvent.mouseLocation,
            state: detection.state,
            isVisible: includeVisibility
                ? (CursorVisibilitySPI.isVisible() ?? true)
                : true,
            leftButtonDown: buttons.left,
            rightButtonDown: buttons.right,
            middleButtonDown: buttons.middle,
            cursorFingerprint: detection.fingerprint,
            cursorHotspot: detection.hotspot
        )
    }

    public func currentSnapshot(
        forceRefresh: Bool = false,
        includeVisibility: Bool = true
    ) -> CursorSnapshot {
        snapshot(
            forceRefresh: forceRefresh,
            includeVisibility: includeVisibility
        )
    }

    public func currentButtonStates() -> (left: Bool, right: Bool, middle: Bool) {
        (
            currentButtonState(.left),
            currentButtonState(.right),
            currentButtonState(.middle)
        )
    }

    public func currentButtonState(_ button: MouseButton) -> Bool {
        lock.lock()
        let observed = observedButtons[button] ?? false
        lock.unlock()
        return Self.sourceButtonState(button) || observed
    }

    private func handleButtonEvent(_ event: NSEvent) {
        let pressed: Bool
        let button: MouseButton
        switch event.type {
        case .leftMouseDown:
            button = .left
            pressed = true
        case .leftMouseUp:
            button = .left
            pressed = false
        case .rightMouseDown:
            button = .right
            pressed = true
        case .rightMouseUp:
            button = .right
            pressed = false
        case .otherMouseDown:
            guard event.buttonNumber == 2 else {
                return
            }
            button = .middle
            pressed = true
        case .otherMouseUp:
            guard event.buttonNumber == 2 else {
                return
            }
            button = .middle
            pressed = false
        default:
            return
        }

        lock.lock()
        observedButtons[button] = pressed
        lock.unlock()
    }

    private static func sourceButtonState(_ button: MouseButton) -> Bool {
        let sourceButton: CGMouseButton
        switch button {
        case .left:
            sourceButton = .left
        case .right:
            sourceButton = .right
        case .middle:
            sourceButton = .center
        }
        return CGEventSource.buttonState(.combinedSessionState, button: sourceButton)
    }
}
