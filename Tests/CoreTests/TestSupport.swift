import Foundation
import simd
import MorphCursorCore

struct TestFailure: Error, CustomStringConvertible {
    let message: String

    var description: String {
        message
    }
}

func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw TestFailure(message: message)
    }
}

func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw TestFailure(message: "\(message): got \(actual), expected \(expected)")
    }
}

func checkClose(
    _ actual: Double,
    _ expected: Double,
    tolerance: Double = 1e-9,
    _ message: String
) throws {
    if !actual.isFinite || abs(actual - expected) > tolerance {
        throw TestFailure(
            message: "\(message): got \(actual), expected \(expected) ± \(tolerance)"
        )
    }
}

func vectorClose(
    _ actual: SIMD2<Double>,
    _ expected: SIMD2<Double>,
    tolerance: Double = 1e-9
) -> Bool {
    simd_distance(actual, expected) <= tolerance
}

func shake(_ time: Double) -> SIMD2<Double> {
    SIMD2<Double>(82 * sin(9 * Double.pi * time), 0)
}

func sampleFinder(
    settings: CursorSettings = CursorSettings(),
    fps: Int = 120,
    dpi: Double = 1,
    duration: Double = 2,
    blocked: Bool = false,
    path: (Double) -> SIMD2<Double>
) -> [FinderFrame] {
    let finder = PointerFinder()
    let count = Int(Double(fps) * duration)
    return (0..<count).map { index in
        let time = Double(index) / Double(fps)
        return finder.step(
            position: path(time) * dpi,
            dt: 1 / Double(fps),
            dpi: dpi,
            settings: settings,
            blocked: blocked
        )
    }
}
