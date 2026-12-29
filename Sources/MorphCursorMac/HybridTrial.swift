import AppKit
import Foundation

@MainActor
final class HybridTrial {
    private var nextSample: TimeInterval = 0
    private(set) var counts: [String: Int] = [:]
    var ordinaryBounds: CGRect?

    func sample(
        now: TimeInterval,
        surface: ProtectedSurfaceKind?,
        point: CGPoint,
        native: NativeCursorSession,
        detector: CursorStateDetector
    ) {
        guard now >= nextSample else { return }
        nextSample = now + 0.035
        let fallback = ordinaryBounds?.contains(point) == true ? "ordinary" : "unclassified"
        let reading = native.readback(detector: detector, visible: CursorVisibilitySPI.isVisible())
        let key = (surface?.rawValue ?? fallback) + " " + reading
        counts[key, default: 0] += 1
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
        for key in trial.counts.keys.sorted() {
            print(key, trial.counts[key] ?? 0)
        }
        for kind in [ProtectedSurfaceKind.dock, .missionControl, .snowShotUI] {
            if !trial.counts.keys.contains(where: { $0.hasPrefix(kind.rawValue + " ") }) {
                print(kind.rawValue, "not-observed")
            }
        }
        print("HYBRID_END")
        return 0
    }
}
