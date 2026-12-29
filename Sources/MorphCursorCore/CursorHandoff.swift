import Foundation

public struct CursorHandoff {
    public private(set) var ownsHide = false
    public private(set) var retryAfter: TimeInterval = 0
    private let retryInterval: TimeInterval = 0.125

    public init() {}

    public mutating func surfaceChanged() {
        retryAfter = 0
    }

    public mutating func present(
        now: TimeInterval,
        frameReady: Bool,
        visible: () -> Bool?,
        hide: () -> Bool,
        show: () -> Bool
    ) -> Bool {
        guard frameReady else {
            restore(show: show)
            return false
        }

        let reclaiming = ownsHide
        if ownsHide {
            guard visible() != false else { return true }
            guard release(show: show) else { return visible() != true }
        }
        guard now >= retryAfter else { return false }
        retryAfter = now + retryInterval
        guard visible() != nil, hide() else { return false }
        ownsHide = true
        if visible() == false {
            if !reclaiming { retryAfter = 0 }
            return true
        }
        let released = release(show: show)
        return !released && visible() != true
    }

    @discardableResult
    public mutating func restore(show: () -> Bool) -> Bool {
        retryAfter = 0
        return release(show: show)
    }

    private mutating func release(show: () -> Bool) -> Bool {
        guard ownsHide else { return true }
        guard show() else { return false }
        ownsHide = false
        return true
    }
}
