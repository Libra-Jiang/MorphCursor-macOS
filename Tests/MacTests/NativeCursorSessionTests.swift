import AppKit
import MorphCursorCore
import Testing
@testable import MorphCursorMac

@MainActor
@Test func verifiesRestoresAndRespectsOtherApplications() throws {
    _ = NSApplication.shared
    let system = NSCursor.arrow
    let original = try #require(CursorStateDetector.fingerprint(of: system))
    let source = CursorSnapshot(state: .arrow, cursorFingerprint: original)
    var current = system
    var controls: [Bool] = []
    let session = NativeCursorSession(
        read: { current }, apply: { current = $0 },
        backgroundControl: { controls.append($0); return true }
    )
    let settings = CursorSettings()
    #expect(session.install(snapshot: source, state: .arrow, settings: settings, now: 1))
    #expect(current !== system)
    let installed = try #require(CursorStateDetector.fingerprint(of: current))
    let readback = CursorSnapshot(state: .unknown, cursorFingerprint: installed)
    #expect(session.sourceSnapshot(readback) == source)
    #expect(session.install(snapshot: source, state: .arrow, settings: settings, now: 1.1))
    #expect(session.accepted == 1)
    session.restore()
    #expect(current === system)
    #expect(session.install(snapshot: source, state: .arrow, settings: settings, now: 2))
    current = .iBeam
    let textCursor = current
    session.restore()
    #expect(current === textCursor)
    #expect(controls == [true, false, true, false])
}

@MainActor
@Test func reclaimsOneRevealWithoutFightingRepeatedOverrides() throws {
    _ = NSApplication.shared
    let original = try #require(CursorStateDetector.fingerprint(of: NSCursor.arrow))
    let source = CursorSnapshot(state: .arrow, cursorFingerprint: original)
    var current = NSCursor.arrow
    let session = NativeCursorSession(read: { current }, apply: { current = $0 })
    let settings = CursorSettings()
    #expect(session.install(snapshot: source, state: .arrow, settings: settings, now: 1))
    current = .arrow
    let revealed = session.sourceSnapshot(source)
    #expect(session.install(snapshot: revealed, state: .arrow, settings: settings, now: 1.05))
    current = .arrow
    let forced = session.sourceSnapshot(source)
    #expect(!session.install(snapshot: forced, state: .arrow, settings: settings, now: 1.10))
    #expect(session.needsRetry(at: 1.31))
    #expect(session.install(snapshot: forced, state: .arrow, settings: settings, now: 1.31))
    session.restore()
    #expect(current === NSCursor.arrow)
}

@MainActor
@Test func rejectsUnchangedNativeCursorAndBacksOff() throws {
    _ = NSApplication.shared
    let original = try #require(CursorStateDetector.fingerprint(of: NSCursor.arrow))
    let source = CursorSnapshot(state: .arrow, cursorFingerprint: original)
    var writes = 0
    let session = NativeCursorSession(read: { .arrow }, apply: { _ in writes += 1 })
    for frame in 0..<120 {
        let now = Double(frame) / 120
        #expect(!session.install(snapshot: source, state: .arrow, settings: CursorSettings(), now: now))
    }
    #expect(writes == 1)
    #expect(session.rejected == 1)
    session.restore()
    #expect(writes == 1)
    #expect(!session.install(snapshot: CursorSnapshot(), state: .unknown, settings: CursorSettings(), now: 2))
    #expect(writes == 1)
}
