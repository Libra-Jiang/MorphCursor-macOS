import Foundation

public enum SystemCursorScale {
    public static func resolveCanvasSize(cursorSize: Double, systemDpi: UInt32) -> Int {
        let size = Int(
            (
                32
                    * min(max(cursorSize, 0.5), 3)
                    * Double(min(max(systemDpi, 96), 480))
                    / 96.0
            ).rounded(.toNearestOrEven)
        )
        let clamped = min(max(size, 16), 480)
        return clamped % 2 == 0 ? clamped : clamped + 1
    }
}
