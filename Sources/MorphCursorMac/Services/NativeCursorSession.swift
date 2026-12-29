import AppKit
import MorphCursorCore

@MainActor
final class NativeCursorSession {
    private struct Ownership {
        let original: NSCursor
        let originalState: CursorState
        let themeState: CursorState
        let originalFingerprint: String
        let signatures: Set<String>
        let cursor: NSCursor
        let installedHotspot: CGPoint

        func matches(signature: String, hotspot: CGPoint?) -> Bool {
            signatures.contains(signature) && hotspot == installedHotspot
        }
    }

    private let assets = NativeCursorAssets()
    private let read: () -> NSCursor?
    private let apply: (NSCursor) -> Void
    private let backgroundControl: (Bool) -> Bool
    private var backgroundEnabled = false
    private var ownership: Ownership?
    private var nextAttempt: TimeInterval = 0
    private var attempted = false
    private var lastSuccess: TimeInterval = -.infinity
    private(set) var accepted = 0
    private(set) var rejected = 0
    private(set) var displaced = 0

    convenience init() {
        self.init(
            read: { NSCursor.currentSystem },
            apply: { $0.set() },
            backgroundControl: CursorVisibilitySPI.setBackgroundCursorChangesEnabled
        )
    }

    init(
        read: @escaping () -> NSCursor?,
        apply: @escaping (NSCursor) -> Void,
        backgroundControl: @escaping (Bool) -> Bool = { _ in false }
    ) {
        self.read = read
        self.apply = apply
        self.backgroundControl = backgroundControl
    }

    private func endBackgroundControl() {
        guard backgroundEnabled else { return }
        _ = backgroundControl(false)
        backgroundEnabled = false
    }

    func surfaceChanged() {
        nextAttempt = 0
    }

    func sourceSnapshot(_ observed: CursorSnapshot) -> CursorSnapshot {
        guard let ownership else { return observed }
        guard let signature = observed.cursorFingerprint else {
            var missing = observed
            missing.state = .unknown
            return missing
        }
        guard ownership.matches(signature: signature, hotspot: observed.cursorHotspot ?? read()?.hotSpot) else {
            self.ownership = nil
            endBackgroundControl()
            if observed.state != ownership.originalState { nextAttempt = 0 }
            displaced += 1
            return observed
        }
        var source = observed
        source.state = ownership.originalState
        source.cursorFingerprint = ownership.originalFingerprint
        if source.cursorHotspot != nil { source.cursorHotspot = ownership.original.hotSpot }
        return source
    }

    func needsRetry(at now: TimeInterval) -> Bool {
        attempted && ownership == nil && now >= nextAttempt
    }

    func readback(detector: CursorStateDetector, visible: Bool?) -> String {
        guard let visible else { return "unreadable" }
        guard visible else { return "hidden" }
        guard let cursor = read(), let sample = detector.observe(cursor) else {
            return "unreadable"
        }
        guard sample.hasPixels else { return "transparent" }
        if let ownership, ownership.matches(signature: sample.fingerprint, hotspot: cursor.hotSpot) {
            return "theme-" + ownership.themeState.rawValue
        }
        return sample.state == .unknown ? "other" : "system-" + sample.state.rawValue
    }

    @discardableResult
    func install(
        snapshot: CursorSnapshot,
        state: CursorState,
        settings: CursorSettings,
        now: TimeInterval
    ) -> Bool {
        guard state != .unknown,
              let sourceSignature = snapshot.cursorFingerprint,
              snapshot.state != .unknown || (state == .move && CursorVisibilityPolicy.isKnownMoveCursor(sourceSignature)),
              let candidate = assets.cursor(settings: settings, state: state) else {
            restore()
            return false
        }
        if ownership?.cursor === candidate { return true }
        if ownership != nil { restore() }
        guard now >= nextAttempt else { return false }
        nextAttempt = now + 0.25
        attempted = true
        guard let original = read(),
              snapshot.cursorHotspot == nil || original.hotSpot == snapshot.cursorHotspot,
              CursorStateDetector.fingerprint(of: original) == sourceSignature else {
            return false
        }
        let signatures = Set(candidate.image.representations.compactMap { representation -> String? in
            guard let bitmap = representation as? NSBitmapImageRep else { return nil }
            return CursorStateDetector.fingerprint(of: bitmap)
        })
        guard !signatures.isEmpty, !signatures.contains(sourceSignature) else { return false }
        backgroundEnabled = backgroundControl(true)
        apply(candidate)
        guard let current = read(), let observed = CursorStateDetector.fingerprint(of: current),
              signatures.contains(observed) else {
            endBackgroundControl()
            rejected += 1
            nextAttempt = now + 1
            return false
        }
        guard abs(current.hotSpot.x - candidate.hotSpot.x) < 1,
              abs(current.hotSpot.y - candidate.hotSpot.y) < 1 else {
            apply(original)
            endBackgroundControl()
            rejected += 1
            nextAttempt = now + 1
            return false
        }
        ownership = Ownership(
            original: original, originalState: snapshot.state, themeState: state,
            originalFingerprint: sourceSignature, signatures: signatures, cursor: candidate,
            installedHotspot: current.hotSpot
        )
        accepted += 1
        if now - lastSuccess >= 0.25 { nextAttempt = now }
        lastSuccess = now
        return true
    }

    func restore() {
        defer { endBackgroundControl() }
        attempted = false
        nextAttempt = 0
        guard let ownership else { return }
        self.ownership = nil
        guard let current = read(), let signature = CursorStateDetector.fingerprint(of: current),
              ownership.matches(signature: signature, hotspot: current.hotSpot) else { return }
        apply(ownership.original)
    }

    static func checkNativeReadback() -> Int32 {
        let tracker = CursorTracker(installsButtonMonitors: false)
        let source = tracker.snapshot(forceRefresh: true)
        let security = SessionStateDetector.current(forceRefresh: true)
        guard security.isInteractive, !security.isSecureInputEnabled,
              CursorVisibilitySPI.isVisible() == true, !source.leftButtonDown,
              !source.rightButtonDown, !source.middleButtonDown,
              [.arrow, .link, .text].contains(source.state) else {
            print("Hybrid check skipped: native cursor unavailable or busy")
            return 2
        }
        let session = NativeCursorSession()
        let settings = PresetCatalog.create(.vibeMinimal)
        let applied = session.install(
            snapshot: source, state: source.state, settings: settings,
            now: ProcessInfo.processInfo.systemUptime
        )
        defer { session.restore() }
        let start = ProcessInfo.processInfo.systemUptime
        if let signatures = session.ownership?.signatures {
            print("Theme fingerprints " + signatures.sorted().joined(separator: " "))
        }
        var samples = 0
        var matches = 0
        var moved = false
        repeat {
            let sample = tracker.snapshot(forceRefresh: true)
            if sample.location != source.location { moved = true }
            samples += 1
            if let signature = sample.cursorFingerprint, sample.isVisible,
               session.ownership?.matches(signature: signature, hotspot: sample.cursorHotspot) == true {
                matches += 1
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        } while ProcessInfo.processInfo.systemUptime - start < 0.25
        let stable = applied && matches == samples
        session.restore()
        let after = tracker.snapshot(forceRefresh: true)
        let restored = after.cursorFingerprint == source.cursorFingerprint
        print("Hybrid check source=\(source.state.rawValue) verified=\(applied) matches=\(matches)/\(samples) moved=\(moved) restored=\(restored) visible=\(after.isVisible)")
        return stable && restored && after.isVisible ? 0 : 1
    }
}
