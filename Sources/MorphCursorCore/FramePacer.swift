import Foundation

public final class FramePacer {
    private var lastCompositionTicks: Int64 = 0
    private var accumulatedTicks = 0.0

    public init() {}

    public func shouldRender(
        nowTicks: Int64,
        ticksPerSecond: Int64,
        targetRefreshRate: Int
    ) -> Bool {
        let refreshRate = min(max(targetRefreshRate, 30), 240)
        let targetTicks = Double(ticksPerSecond) / Double(refreshRate)
        if lastCompositionTicks == 0 {
            accumulatedTicks = targetTicks
        } else {
            let compositionDelta = Double(nowTicks - lastCompositionTicks)
            accumulatedTicks = compositionDelta > targetTicks * 4
                ? targetTicks
                : accumulatedTicks + compositionDelta
        }
        lastCompositionTicks = nowTicks
        let timingTolerance = targetTicks * 0.08
        if accumulatedTicks + timingTolerance < targetTicks {
            return false
        }
        accumulatedTicks = max(0, accumulatedTicks - targetTicks)
        if accumulatedTicks > targetTicks * 2 {
            accumulatedTicks = 0
        }
        return true
    }

    public func reset() {
        lastCompositionTicks = 0
        accumulatedTicks = 0
    }
}
