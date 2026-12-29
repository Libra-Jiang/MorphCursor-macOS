import AppKit
import Foundation

struct TrialAttribution {
    static let maximumGap: TimeInterval = 0.4
    private struct Window: Equatable {
        let kind: ProtectedSurfaceKind?
        let number: Int
        let bounds: CGRect
    }

    private var window: Window?
    private var observedAt: TimeInterval = -.infinity
    private var pending: [String: Int] = [:]
    private(set) var counts: [String: Int] = [:]

    mutating func observe(
        kind: ProtectedSurfaceKind?, windowNumber: Int, bounds: CGRect, now: TimeInterval
    ) {
        let next = Window(kind: kind, number: windowNumber, bounds: bounds)
        let confirmed = window == next && isFresh(now)
        flush(to: confirmed ? (kind?.rawValue ?? "ordinary") : "unclassified")
        window = next
        observedAt = now
    }

    mutating func sample(reading: String, point: CGPoint, now: TimeInterval) {
        guard let window, isFresh(now), window.bounds.contains(point) else {
            invalidate()
            counts["unclassified " + reading, default: 0] += 1
            return
        }
        pending[reading, default: 0] += 1
    }

    mutating func invalidate() {
        flush(to: "unclassified")
        window = nil
    }

    private func isFresh(_ now: TimeInterval) -> Bool {
        now >= observedAt && now <= observedAt + Self.maximumGap
    }

    private mutating func flush(to label: String) {
        for (reading, count) in pending {
            counts[label + " " + reading, default: 0] += count
        }
        pending.removeAll(keepingCapacity: true)
    }
}

@MainActor
final class HybridTrial {
    private static let targets: [ProtectedSurfaceKind] = [.dock, .missionControl, .snowShotUI]
    private var nextSample: TimeInterval = 0
    private var attribution = TrialAttribution()
    private var observed = Set<ProtectedSurfaceKind>()

    func invalidate() {
        attribution.invalidate()
    }

    func confirm(_ observation: ProtectedSurfaceDetector.Observation, point: CGPoint, now: TimeInterval) {
        if let surface = observation.surface, surface.bounds.contains(point) {
            attribution.observe(
                kind: surface.kind, windowNumber: surface.windowNumber, bounds: surface.bounds, now: now
            )
            let kind = surface.kind
            if Self.targets.contains(kind), !observed.contains(kind),
               attribution.counts.keys.contains(where: { $0.hasPrefix(kind.rawValue + " ") }) {
                observed.insert(kind)
                print("HYBRID_OBSERVED", kind.rawValue)
                fflush(stdout)
            }
        } else if let ordinary = observation.ordinary, ordinary.bounds.contains(point) {
            attribution.observe(kind: nil, windowNumber: ordinary.number, bounds: ordinary.bounds, now: now)
        } else {
            invalidate()
        }
    }

    func sample(
        now: TimeInterval,
        point: CGPoint,
        native: NativeCursorSession,
        detector: CursorStateDetector
    ) {
        guard now >= nextSample else { return }
        nextSample = now + 0.035
        let reading = native.readback(detector: detector, visible: CursorVisibilitySPI.isVisible())
        attribution.sample(reading: reading, point: point, now: now)
    }

    static func run() -> Int32 {
        let session = SessionStateDetector.current(forceRefresh: true)
        guard session.isInteractive, !session.isSecureInputEnabled else { return 2 }
        let trial = HybridTrial()
        let controller = OverlayController(settings: SettingsStore().load(), hybrid: true, trial: trial)
        let monitor = SessionMonitor()
        monitor.onEvent = { [weak controller] event in
            controller?.handleSessionEvent(event)
        }
        controller.start()
        print("HYBRID_READY")
        fflush(stdout)
        let end = ProcessInfo.processInfo.systemUptime + 60
        while ProcessInfo.processInfo.systemUptime < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let current = SessionStateDetector.current()
            if !current.isInteractive || current.isSecureInputEnabled { break }
        }
        monitor.stop()
        controller.stop()
        trial.invalidate()
        let counts = trial.attribution.counts
        for key in counts.keys.sorted() {
            print(key, counts[key] ?? 0)
        }
        for kind in targets where !trial.observed.contains(kind) {
            print(kind.rawValue, "not-observed")
        }
        print("HYBRID_END")
        return 0
    }
}
