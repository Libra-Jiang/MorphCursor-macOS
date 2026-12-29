import Foundation
import Testing
@testable import MorphCursorMac

private let attributionBounds = CGRect(x: -1920, y: -1080, width: 1920, height: 1080)
private let attributionPoint = CGPoint(x: -900, y: -40)

@Test func trialAttributesOnlyBetweenMatchingObservations() {
    var attribution = TrialAttribution()
    attribution.observe(kind: nil, windowNumber: 1, bounds: attributionBounds, now: 0)
    attribution.sample(reading: "other", point: attributionPoint, now: 0.2)
    #expect(attribution.counts.isEmpty)
    attribution.observe(kind: nil, windowNumber: 1, bounds: attributionBounds, now: 0.4)
    attribution.sample(reading: "other", point: attributionPoint, now: 0.45)
    attribution.observe(kind: .dock, windowNumber: 1, bounds: attributionBounds, now: 0.5)
    attribution.sample(reading: "theme-Arrow", point: attributionPoint, now: 0.55)
    attribution.observe(kind: .dock, windowNumber: 1, bounds: attributionBounds, now: 0.6)
    attribution.sample(reading: "system-Arrow", point: attributionPoint, now: 0.65)
    attribution.observe(kind: .missionControl, windowNumber: 1, bounds: attributionBounds, now: 0.7)
    attribution.sample(reading: "system-Arrow", point: attributionPoint, now: 0.75)
    attribution.observe(kind: .missionControl, windowNumber: 1, bounds: attributionBounds, now: 0.8)
    #expect(attribution.counts == [
        "ordinary other": 1, "unclassified other": 1, "dock theme-Arrow": 1,
        "unclassified system-Arrow": 1, "missionControl system-Arrow": 1
    ])
}

@Test func trialRejectsChangedWindowNumbersAndDisplayBounds() {
    let otherDisplayBounds = attributionBounds.offsetBy(dx: 1920, dy: 1080)
    for (windowNumber, bounds) in [(2, attributionBounds), (1, otherDisplayBounds)] {
        var attribution = TrialAttribution()
        attribution.observe(kind: .dock, windowNumber: 1, bounds: attributionBounds, now: 0)
        attribution.sample(reading: "theme-Arrow", point: attributionPoint, now: 0.1)
        attribution.observe(kind: .dock, windowNumber: windowNumber, bounds: bounds, now: 0.2)
        attribution.sample(reading: "theme-Arrow", point: CGPoint(x: bounds.midX, y: bounds.midY), now: 0.25)
        attribution.observe(kind: .dock, windowNumber: windowNumber, bounds: bounds, now: 0.3)
        #expect(attribution.counts == ["unclassified theme-Arrow": 1, "dock theme-Arrow": 1])
    }
}

@Test func trialOutOfBoundsFlushesPendingAndInvalidatesWindow() {
    var attribution = TrialAttribution()
    attribution.observe(kind: .snowShotUI, windowNumber: 1, bounds: attributionBounds, now: 0)
    attribution.sample(reading: "transparent", point: attributionPoint, now: 0.1)
    attribution.sample(reading: "hidden", point: CGPoint(x: 100, y: 100), now: 0.2)
    attribution.sample(reading: "transparent", point: attributionPoint, now: 0.25)
    attribution.observe(kind: .snowShotUI, windowNumber: 1, bounds: attributionBounds, now: 0.3)
    attribution.sample(reading: "transparent", point: attributionPoint, now: 0.35)
    attribution.observe(kind: .snowShotUI, windowNumber: 1, bounds: attributionBounds, now: 0.4)
    #expect(attribution.counts == [
        "unclassified transparent": 2, "unclassified hidden": 1, "snowShotUI transparent": 1
    ])
}

@Test func trialExpiresOnSamplesAndObservations() {
    var attribution = TrialAttribution()
    attribution.sample(reading: "hidden", point: attributionPoint, now: 0)
    attribution.observe(kind: .dock, windowNumber: 1, bounds: attributionBounds, now: 1)
    attribution.sample(reading: "theme-Arrow", point: attributionPoint, now: 1.125)
    attribution.sample(reading: "hidden", point: attributionPoint, now: 1.5)
    attribution.observe(kind: .dock, windowNumber: 1, bounds: attributionBounds, now: 1.625)
    attribution.sample(reading: "theme-Arrow", point: attributionPoint, now: 1.75)
    attribution.observe(kind: .dock, windowNumber: 1, bounds: attributionBounds, now: 2.125)
    attribution.sample(reading: "theme-Arrow", point: attributionPoint, now: 2.25)
    attribution.observe(kind: .dock, windowNumber: 1, bounds: attributionBounds, now: 2.5)
    #expect(attribution.counts == [
        "unclassified hidden": 2, "unclassified theme-Arrow": 2, "dock theme-Arrow": 1
    ])
}

@Test func trialSuspendAndExitInvalidationsDoNotCountSamplesTwice() {
    var attribution = TrialAttribution()
    attribution.observe(kind: .snowShotUI, windowNumber: 1, bounds: attributionBounds, now: 0)
    attribution.sample(reading: "transparent", point: attributionPoint, now: 0.1)
    attribution.observe(kind: .snowShotUI, windowNumber: 1, bounds: attributionBounds, now: 0.2)
    attribution.sample(reading: "transparent", point: attributionPoint, now: 0.25)
    attribution.invalidate()
    attribution.invalidate()
    attribution.sample(reading: "hidden", point: attributionPoint, now: 0.3)
    attribution.invalidate()
    #expect(attribution.counts == [
        "snowShotUI transparent": 1, "unclassified transparent": 1, "unclassified hidden": 1
    ])
}
