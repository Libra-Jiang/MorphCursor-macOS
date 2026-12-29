import AppKit
import MorphCursorCore
import Testing
@testable import MorphCursorMac

@Suite("Hybrid surface transitions")
@MainActor
struct HybridTransitionTests {
    @Test func surfaceChangeClearsBackoffAfterRepeatedSystemReclaims() throws {
        let doubles = try HybridTransitionDoubles()
        let session = doubles.session
        let settings = CursorSettings()

        #expect(session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 10))
        doubles.current = doubles.original
        #expect(session.sourceSnapshot(doubles.source) == doubles.source)
        #expect(session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 10.05))
        doubles.current = doubles.original
        #expect(session.sourceSnapshot(doubles.source) == doubles.source)
        #expect(!session.needsRetry(at: 10.10))
        #expect(!session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 10.10))
        #expect(doubles.applied.count == 2)
        #expect(doubles.controls == [true, false, true, false])

        session.surfaceChanged()

        #expect(session.needsRetry(at: 10.10))
        #expect(doubles.current === doubles.original)
        #expect(doubles.applied.count == 2)
        #expect(doubles.controls == [true, false, true, false])
        #expect(session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 10.10))
        #expect(session.accepted == 3)
        #expect(session.displaced == 2)
        session.restore()
        #expect(doubles.current === doubles.original)
        #expect(doubles.applied.count == 4)
        #expect(doubles.controls == [true, false, true, false, true, false])
    }

    @Test func surfaceChangeClearsRejectedInstallCooldown() throws {
        let doubles = try HybridTransitionDoubles()
        let session = doubles.session
        let settings = CursorSettings()
        doubles.acceptsWrites = false

        #expect(!session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 20))
        #expect(session.rejected == 1)
        #expect(!session.needsRetry(at: 20.10))
        #expect(!session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 20.10))
        #expect(doubles.applied.count == 1)
        #expect(doubles.controls == [true, false])

        session.surfaceChanged()

        #expect(session.needsRetry(at: 20.10))
        #expect(doubles.applied.count == 1)
        #expect(doubles.controls == [true, false])
        doubles.acceptsWrites = true
        #expect(session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 20.10))
        #expect(session.accepted == 1)
        #expect(session.rejected == 1)
        session.restore()
        #expect(doubles.current === doubles.original)
        #expect(doubles.applied.count == 3)
        #expect(doubles.controls == [true, false, true, false])
    }

    @Test func surfaceChangeKeepsOwnedCursorUntilOnePairedRestore() throws {
        let doubles = try HybridTransitionDoubles()
        let session = doubles.session
        let settings = CursorSettings()
        #expect(session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 30))
        let themed = doubles.current
        let observed = try doubles.snapshot(of: themed)

        session.surfaceChanged()
        session.surfaceChanged()

        #expect(doubles.current === themed)
        #expect(doubles.applied.count == 1)
        #expect(doubles.controls == [true])
        #expect(session.sourceSnapshot(observed) == doubles.source)
        #expect(!session.needsRetry(at: 30.01))
        #expect(session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 30.01))
        #expect(session.accepted == 1)
        #expect(doubles.applied.count == 1)
        session.restore()
        #expect(doubles.current === doubles.original)
        #expect(doubles.applied.count == 2)
        #expect(doubles.controls == [true, false])
        session.restore()
        #expect(doubles.applied.count == 2)
        #expect(doubles.controls == [true, false])
        #expect(!session.needsRetry(at: 31))
    }

    @Test(arguments: [false, true])
    func surfaceChangePreservesAnotherApplicationsCursor(reconcileSnapshot: Bool) throws {
        let doubles = try HybridTransitionDoubles()
        let session = doubles.session
        let settings = CursorSettings()
        #expect(session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 40))
        let foreign = try HybridTransitionDoubles.makeCursor(color: [255, 0, 0, 255])
        let observed = try doubles.snapshot(of: foreign, state: .text)
        #expect(observed.cursorFingerprint != doubles.source.cursorFingerprint)
        doubles.current = foreign

        session.surfaceChanged()

        #expect(doubles.current === foreign)
        #expect(doubles.applied.count == 1)
        #expect(doubles.controls == [true])
        if reconcileSnapshot {
            #expect(session.sourceSnapshot(observed) == observed)
            #expect(session.displaced == 1)
            #expect(doubles.controls == [true, false])
            #expect(!session.install(snapshot: doubles.source, state: .arrow, settings: settings, now: 40.01))
        }
        session.restore()
        session.restore()
        #expect(doubles.current === foreign)
        #expect(doubles.applied.count == 1)
        #expect(doubles.controls == [true, false])
    }

    @Test(arguments: [false, true])
    func restorePreservesMatchingImageWithForeignHotspot(horizontal: Bool) throws {
        let doubles = try HybridTransitionDoubles()
        let session = doubles.session
        #expect(session.install(snapshot: doubles.source, state: .arrow, settings: CursorSettings(), now: 50))
        let themed = doubles.current
        let foreign = doubles.cursorWithDifferentHotspot(from: themed, horizontal: horizontal)
        let themedSignature = try #require(CursorStateDetector.fingerprint(of: themed))
        let foreignSignature = try #require(CursorStateDetector.fingerprint(of: foreign))
        #expect(foreignSignature == themedSignature)
        #expect(foreign.hotSpot != themed.hotSpot)
        doubles.current = foreign

        session.surfaceChanged()

        #expect(doubles.current === foreign)
        #expect(doubles.applied.count == 1)
        #expect(doubles.controls == [true])
        session.restore()
        session.restore()
        #expect(doubles.current === foreign)
        #expect(doubles.applied.count == 1)
        #expect(doubles.controls == [true, false])
    }

    @Test(arguments: [false, true])
    func sourceSnapshotRejectsMatchingImageWithForeignHotspot(horizontal: Bool) throws {
        let doubles = try HybridTransitionDoubles()
        let session = doubles.session
        #expect(session.install(snapshot: doubles.source, state: .arrow, settings: CursorSettings(), now: 60))
        let themed = doubles.current
        let foreign = doubles.cursorWithDifferentHotspot(from: themed, horizontal: horizontal)
        let themedSignature = try #require(CursorStateDetector.fingerprint(of: themed))
        let observed = try doubles.snapshot(of: foreign)
        #expect(observed.cursorFingerprint == themedSignature)
        #expect(foreign.hotSpot != themed.hotSpot)
        doubles.current = foreign

        session.surfaceChanged()

        #expect(doubles.applied.count == 1)
        #expect(doubles.controls == [true])
        #expect(session.sourceSnapshot(observed) == observed)
        #expect(session.displaced == 1)
        #expect(doubles.controls == [true, false])
        session.restore()
        #expect(doubles.current === foreign)
        #expect(doubles.applied.count == 1)
        #expect(doubles.controls == [true, false])
    }
}

@MainActor
private final class HybridTransitionDoubles {
    let original: NSCursor
    let source: MorphCursorMac.CursorSnapshot
    var current: NSCursor
    var acceptsWrites = true
    var applied: [NSCursor] = []
    var controls: [Bool] = []

    lazy var session = NativeCursorSession(
        read: { [unowned self] in self.current },
        apply: { [unowned self] cursor in
            self.applied.append(cursor)
            if self.acceptsWrites { self.current = cursor }
        },
        backgroundControl: { [unowned self] enabled in
            self.controls.append(enabled)
            return true
        }
    )

    init() throws {
        let cursor = try Self.makeCursor(color: [255, 255, 255, 255])
        original = cursor
        current = cursor
        source = MorphCursorMac.CursorSnapshot(
            state: .arrow,
            cursorFingerprint: try #require(CursorStateDetector.fingerprint(of: cursor))
        )
    }

    static func makeCursor(color: [UInt8]) throws -> NSCursor {
        try #require(NativeCursorAssets.makeCursor(
            pixelWidth: 4,
            pixelHeight: 4,
            pointSize: NSSize(width: 2, height: 2),
            hotspot: .zero,
            premultipliedRGBA: Data(Array(repeating: color, count: 16).flatMap { $0 })
        ))
    }

    func snapshot(of cursor: NSCursor, state: CursorState = .unknown) throws -> MorphCursorMac.CursorSnapshot {
        MorphCursorMac.CursorSnapshot(
            state: state,
            cursorFingerprint: try #require(CursorStateDetector.fingerprint(of: cursor))
        )
    }

    func cursorWithDifferentHotspot(from cursor: NSCursor, horizontal: Bool) -> NSCursor {
        var hotspot = cursor.hotSpot
        if horizontal {
            hotspot.x += hotspot.x >= 2 ? -2 : 2
        } else {
            hotspot.y += hotspot.y >= 2 ? -2 : 2
        }
        return NSCursor(image: cursor.image, hotSpot: hotspot)
    }
}
