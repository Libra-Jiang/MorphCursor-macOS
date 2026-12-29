import MorphCursorCore

private final class CursorSimulation {
    var handoff = CursorHandoff()
    var depth = 0
    var hides = 0
    var shows = 0
    var forced = false
    var revealed = false
    var probeAvailable = true
    var hideSucceeds = true
    var showSucceeds = true
    var visible: Bool { depth == 0 || forced || revealed }

    func hide() -> Bool {
        guard hideSucceeds else { return false }
        precondition(depth == 0)
        depth += 1
        hides += 1
        revealed = false
        return true
    }

    func show() -> Bool {
        guard showSucceeds else { return false }
        precondition(depth == 1)
        depth -= 1
        shows += 1
        return true
    }

    func frame(_ time: Double, ready: Bool = true) -> Bool {
        handoff.present(
            now: time,
            frameReady: ready,
            visible: { self.probeAvailable ? self.visible : nil },
            hide: hide,
            show: show
        )
    }
}

func testCursorHandoff() throws {
    let native = CursorSimulation()
    try check(!native.frame(0, ready: false), "unavailable frame stays native")
    try checkEqual(native.hides, 0, "no hiding before a frame is ready")
    try check(native.frame(0.01), "first frame replaces native")
    native.revealed = true
    try check(native.frame(0.02), "transient reveal reclaimed on the same frame")
    try check(!native.visible, "transient reveal cleared")
    try checkEqual(native.depth, 1, "exactly one outstanding hide")

    for tick in 1...600 {
        let now = Double(tick) / 60
        native.forced = true
        try check(!native.frame(0.02 + now), "sustained reveal yields to native")
        try check(native.visible && native.depth == 0, "never leave a hidden cursor behind")
    }
    try check(native.hides < 90, "no per-frame hide loop")
    try checkEqual(native.hides, native.shows, "forced native has no hide debt")

    native.forced = false
    native.handoff.surfaceChanged()
    try check(native.frame(10.03), "leaving Dock or switching Spaces cancels the delay")
    for tick in 1...240 {
        try check(native.frame(10.03 + Double(tick) / 120), "stable replacement")
    }
    try checkEqual(native.depth, 1, "stable replacement never stacks hides")
    for tick in 1...240 {
        try check(!native.frame(12.04 + Double(tick) / 120, ready: false), "idle native state")
        try check(native.visible, "idle never re-hides native after withdrawal")
    }
    try checkEqual(native.hides, native.shows, "active and idle calls balance")
}

func testCursorRecoveryFailures() throws {
    let native = CursorSimulation()
    native.probeAvailable = false
    try check(!native.frame(0), "unavailable visibility probe keeps native")
    try checkEqual(native.hides, 0, "missing probe skips hide")
    native.probeAvailable = true
    native.hideSucceeds = false
    try check(!native.frame(0.2), "failed hide yields")
    try check(!native.handoff.ownsHide, "failed hide has no matching show")
    native.hideSucceeds = true
    try check(native.frame(0.5), "recovers without changing surface")
    native.showSucceeds = false
    try check(!native.handoff.restore(show: native.show), "failed show reported")
    try check(native.handoff.ownsHide, "failed show remains outstanding")
    native.showSucceeds = true
    try check(native.handoff.restore(show: native.show), "show can be retried")
    try check(native.handoff.restore(show: native.show), "restore is idempotent")
    try checkEqual(native.shows, 1, "only one successful show")
    try check(native.frame(0.51), "resume after restore")
    native.probeAvailable = false
    try check(!native.frame(0.52), "loss of visibility probe releases ownership")
    try check(native.visible && native.depth == 0, "probe loss recovers native")
}
