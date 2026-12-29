import Darwin
import Foundation
import MorphCursorCore

let tests: [(String, () throws -> Void)] = [
    ("Settings clamp and defaults", testSettingsClampAndDefaults),
    ("Follow settings migrate and persist", testFollowSettingsMigration),
    ("Pointer color modes preserve alpha", testPointerColors),
    ("Preset catalog and profiles", testPresetCatalogAndProfiles),
    ("Button and link defaults", testButtonAndLinkDefaults),
    ("Theme codec compatibility", testThemeCodec),
    ("Cursor visibility policy", testVisibilityPolicy),
    ("Dock and Mission Control cursor handoff", testCursorHandoff),
    ("Cursor hide, probe and recovery failures", testCursorRecoveryFailures),
    ("SnowShot screenshot cursor resolution", testSnowShotScreenshotCursorResolution),
    ("Shared cursor snapshot codec", testSharedCursorSnapshotCodec),
    ("Windows protected shell classification", testProtectedShellRouting),
    ("System cursor scale and snapshot", testSystemCursorAndSnapshot),
    ("Spring motion", testSpringMotion),
    ("Visual inertia and anchored drag", testVisualInertia),
    ("Frame pacer", testFramePacer),
    ("Click feedback and button bindings", testClickFeedback),
    ("Finder detects rapid shakes", testFinderRecognition),
    ("Finder ignores circles and quick corrections", testFinderCircleAndCorrection),
    ("Finder momentum and spring return", testFinderMomentum),
    ("Finder ignores ordinary travel and jitter", testFinderNoFalseTriggers),
    ("Finder zoom and jelly profiles", testFinderOptions),
    ("Jelly shape and rebound", testJellyShapeAndRebound),
    ("Finder DPI and variable timing", testFinderScaleAndTiming),
    ("Finder interruptions", testFinderInterruptions),
    ("Finder linear zoom", testFinderLinearZoom),
    ("Finder click ease", testFinderClickEase),
    ("Finder star timing", testFinderStarTiming),
    ("Finder star lifetime", testFinderStarLifetime),
    ("Finder persistence", testFinderPersistence)
]

var failures: [String] = []
for (name, run) in tests {
    do {
        try run()
        print("PASS \(name)")
    } catch {
        failures.append("\(name): \(error)")
        print("FAIL \(name): \(error)")
    }
}

if failures.isEmpty {
    print("PASS All \(tests.count) core tests")
} else {
    print("FAIL \(failures.count) of \(tests.count) core tests")
    exit(1)
}
