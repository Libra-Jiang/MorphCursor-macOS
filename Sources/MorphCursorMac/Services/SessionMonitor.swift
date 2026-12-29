import AppKit
import Foundation

public enum SessionEvent: Equatable, Sendable {
    case applicationActivated(bundleIdentifier: String?, pid: pid_t?)
    case applicationDeactivated(bundleIdentifier: String?, pid: pid_t?)
    case systemWillSleep
    case systemDidWake
    case screensDidSleep
    case screensDidWake
    case sessionResignedActive
    case sessionBecameActive
    case screenLocked
    case screenUnlocked
    case screenParametersChanged
    case activeSpaceChanged
    case systemWillPowerOff
}

struct CursorSession {
    private enum Suspension { case sleep, displays, session, lock, powerOff }
    private var suspended = Set<Suspension>()

    var isSuspended: Bool { !suspended.isEmpty }

    mutating func handle(_ event: SessionEvent) {
        switch event {
        case .systemWillSleep: suspended.insert(.sleep)
        case .systemDidWake: suspended.remove(.sleep)
        case .screensDidSleep: suspended.insert(.displays)
        case .screensDidWake: suspended.remove(.displays)
        case .sessionResignedActive: suspended.insert(.session)
        case .sessionBecameActive: suspended.remove(.session)
        case .screenLocked: suspended.insert(.lock)
        case .screenUnlocked: suspended.remove(.lock)
        case .systemWillPowerOff: suspended.insert(.powerOff)
        case .screenParametersChanged, .activeSpaceChanged,
             .applicationActivated, .applicationDeactivated:
            break
        }
    }
}

public final class SessionMonitor {
    public var onEvent: ((SessionEvent) -> Void)?
    public private(set) var isMonitoring = false

    private var workspaceObservers: [NSObjectProtocol] = []
    private var defaultObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    public init(autoStart: Bool = true) {
        if autoStart {
            start()
        }
    }

    deinit {
        stop()
    }

    public func start() {
        guard !isMonitoring else {
            return
        }
        isMonitoring = true

        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didActivateApplicationNotification) { [weak self] note in
            let application = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.emit(
                .applicationActivated(
                    bundleIdentifier: application?.bundleIdentifier,
                    pid: application?.processIdentifier
                )
            )
        }
        observe(workspace, NSWorkspace.didDeactivateApplicationNotification) { [weak self] note in
            let application = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.emit(
                .applicationDeactivated(
                    bundleIdentifier: application?.bundleIdentifier,
                    pid: application?.processIdentifier
                )
            )
        }
        observe(workspace, NSWorkspace.willSleepNotification) { [weak self] _ in
            self?.emit(.systemWillSleep)
        }
        observe(workspace, NSWorkspace.didWakeNotification) { [weak self] _ in
            self?.emit(.systemDidWake)
        }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] _ in
            self?.emit(.screensDidSleep)
        }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { [weak self] _ in
            self?.emit(.screensDidWake)
        }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { [weak self] _ in
            self?.emit(.sessionResignedActive)
        }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] _ in
            self?.emit(.sessionBecameActive)
        }
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in
            self?.emit(.activeSpaceChanged)
        }
        observe(workspace, NSWorkspace.willPowerOffNotification) { [weak self] _ in
            self?.emit(.systemWillPowerOff)
        }

        defaultObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.emit(.screenParametersChanged)
            }
        )

        let distributed = DistributedNotificationCenter.default()
        distributedObservers.append(
            distributed.addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.emit(.screenLocked)
            }
        )
        distributedObservers.append(
            distributed.addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.emit(.screenUnlocked)
            }
        )
    }

    public func stop() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { workspace.removeObserver($0) }
        workspaceObservers.removeAll()
        defaultObservers.forEach { NotificationCenter.default.removeObserver($0) }
        defaultObservers.removeAll()
        let distributed = DistributedNotificationCenter.default()
        distributedObservers.forEach { distributed.removeObserver($0) }
        distributedObservers.removeAll()
        isMonitoring = false
    }

    public func currentSessionState() -> SessionSecurityState {
        SessionStateDetector.current()
    }

    private func observe(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        handler: @escaping (Notification) -> Void
    ) {
        workspaceObservers.append(
            center.addObserver(
                forName: name,
                object: nil,
                queue: .main,
                using: handler
            )
        )
    }

    private func emit(_ event: SessionEvent) {
        let work: () -> Void = { [weak self] in
            self?.onEvent?(event)
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
