import Darwin
import Foundation

public enum SingleInstanceError: Error, Equatable, LocalizedError {
    case directoryCreationFailed(String)
    case openFailed(String)
    case lockFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .directoryCreationFailed(message):
            return "Unable to prepare the single-instance directory: \(message)"
        case let .openFailed(message):
            return "Unable to open the single-instance lock file: \(message)"
        case let .lockFailed(message):
            return "Unable to acquire the single-instance lock: \(message)"
        }
    }
}

public final class SingleInstanceGuard {
    public static let distributedWakeName = Notification.Name(
        "MorphCursorMac.wakePrimaryInstance"
    )
    public static let localWakeNotification = Notification.Name(
        "MorphCursorMac.didReceiveWakeRequest"
    )

    public var onWakeRequest: (() -> Void)?
    public private(set) var isPrimary = false
    public let lockFileURL: URL

    private var fileDescriptor: Int32 = -1
    private var wakeObserver: NSObjectProtocol?

    public init(lockFileURL: URL? = nil) {
        self.lockFileURL = lockFileURL ?? Self.defaultLockFileURL
    }

    deinit {
        release()
    }

    public static var defaultLockFileURL: URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        return applicationSupport
            .appendingPathComponent("MorphCursorMac", isDirectory: true)
            .appendingPathComponent("instance.lock", isDirectory: false)
    }

    @discardableResult
    public func acquire(wakeExisting: Bool = true) throws -> Bool {
        if fileDescriptor >= 0 {
            return isPrimary
        }

        let directory = lockFileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw SingleInstanceError.directoryCreationFailed(error.localizedDescription)
        }

        let descriptor = open(lockFileURL.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            throw SingleInstanceError.openFailed(lastSystemErrorMessage())
        }

        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            fileDescriptor = descriptor
            isPrimary = true
            writeProcessIdentifier(to: descriptor)
            installWakeObserver()
            return true
        }

        let errorCode = errno
        close(descriptor)
        if errorCode == EWOULDBLOCK || errorCode == EAGAIN {
            if wakeExisting { wakePrimaryInstance() }
            return false
        }
        throw SingleInstanceError.lockFailed(String(cString: strerror(errorCode)))
    }

    public func release() {
        if let wakeObserver {
            DistributedNotificationCenter.default().removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if fileDescriptor >= 0 {
            flock(fileDescriptor, LOCK_UN)
            close(fileDescriptor)
            fileDescriptor = -1
        }
        isPrimary = false
    }

    public static func wakePrimaryInstance() {
        DistributedNotificationCenter.default().post(
            name: distributedWakeName,
            object: nil,
            userInfo: nil
        )
    }

    private func wakePrimaryInstance() {
        Self.wakePrimaryInstance()
    }

    private func installWakeObserver() {
        guard wakeObserver == nil else {
            return
        }
        wakeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.distributedWakeName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.receiveWakeRequest()
        }
    }

    private func receiveWakeRequest() {
        let work = { [weak self] in
            guard let self, self.isPrimary else {
                return
            }
            self.onWakeRequest?()
            NotificationCenter.default.post(
                name: Self.localWakeNotification,
                object: nil
            )
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private func writeProcessIdentifier(to descriptor: Int32) {
        let payload = Data("\(getpid())\n".utf8)
        _ = ftruncate(descriptor, 0)
        _ = lseek(descriptor, 0, SEEK_SET)
        payload.withUnsafeBytes { buffer in
            guard let baseAddress = buffer.baseAddress else {
                return
            }
            _ = write(descriptor, baseAddress, buffer.count)
        }
    }

    private func lastSystemErrorMessage() -> String {
        String(cString: strerror(errno))
    }
}
