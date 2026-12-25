import Foundation

public struct RendererMetrics: Equatable, Sendable {
    public let renderer: String
    public let renderedFrames: Int64
    public let elapsedSeconds: Double
    public let effectiveFramesPerSecond: Double
    public let averageUpdateMilliseconds: Double
    public let configuredRefreshRate: Int

    public init(
        renderer: String,
        renderedFrames: Int64,
        elapsedSeconds: Double,
        effectiveFramesPerSecond: Double,
        averageUpdateMilliseconds: Double,
        configuredRefreshRate: Int
    ) {
        self.renderer = renderer
        self.renderedFrames = renderedFrames
        self.elapsedSeconds = elapsedSeconds
        self.effectiveFramesPerSecond = effectiveFramesPerSecond
        self.averageUpdateMilliseconds = averageUpdateMilliseconds
        self.configuredRefreshRate = configuredRefreshRate
    }
}
