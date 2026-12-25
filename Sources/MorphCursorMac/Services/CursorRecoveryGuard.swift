import CoreGraphics
import Darwin
import Foundation

public final class CursorRecoveryGuard {
    public enum GuardError: Error, Equatable, LocalizedError {
        case invalidParentProcess
        case launchFailed(String)

        public var errorDescription: String? {
            switch self {
            case .invalidParentProcess:
                return "Cursor recovery guard requires a valid parent PID."
            case let .launchFailed(message):
                return "Unable to launch cursor recovery guard: \(message)"
            }
        }
    }

    private var process: Process?
    private var cancelFileURL: URL?
    private var temporaryDirectoryURL: URL?
    private let executableURL: URL?
    private let pollIntervalMilliseconds: Int

    public init(
        executableURL: URL? = nil,
        pollIntervalMilliseconds: Int = 50
    ) {
        self.executableURL = executableURL
        self.pollIntervalMilliseconds = max(10, pollIntervalMilliseconds)
    }

    deinit {
        cancel()
    }

    public var isRunning: Bool {
        process?.isRunning ?? false
    }

    public var guardProcessIdentifier: Int32? {
        guard let process, process.isRunning else {
            return nil
        }
        return process.processIdentifier
    }

    public func start() throws {
        if let process {
            if process.isRunning {
                return
            }
            self.process = nil
            cleanupTemporaryFiles()
        }
        let parentPID = getpid()
        guard parentPID > 1 else {
            throw GuardError.invalidParentProcess
        }

        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent(
                "morphcursor-guard-\(parentPID)-\(UUID().uuidString)",
                isDirectory: true
            )
        let cancelURL = directory.appendingPathComponent("cancel", isDirectory: false)

        do {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw GuardError.launchFailed(error.localizedDescription)
        }

        let process = Process()
        process.executableURL = executableURL
            ?? Bundle.main.executableURL
            ?? URL(fileURLWithPath: CommandLine.arguments[0])
        process.arguments = [
            "--cursor-guard",
            "--parent-pid", "\(parentPID)",
            "--cancel-file", cancelURL.path,
            "--poll-ms", "\(pollIntervalMilliseconds)"
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            try? fileManager.removeItem(at: directory)
            throw GuardError.launchFailed(error.localizedDescription)
        }

        self.process = process
        cancelFileURL = cancelURL
        temporaryDirectoryURL = directory
    }

    public func cancel() {
        guard let process else {
            cleanupTemporaryFiles()
            return
        }

        if process.isRunning, let cancelFileURL {
            try? Data("cancel\n".utf8).write(to: cancelFileURL, options: .atomic)
        }

        let deadline = Date().addingTimeInterval(1.0)
        while process.isRunning && Date() < deadline {
            usleep(20_000)
        }
        if process.isRunning {
            process.terminate()
            let terminateDeadline = Date().addingTimeInterval(0.3)
            while process.isRunning && Date() < terminateDeadline {
                usleep(20_000)
            }
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
        }

        self.process = nil
        cleanupTemporaryFiles()
    }

    public static func runIfRequested(arguments: [String] = CommandLine.arguments) -> Int32? {
        guard arguments.contains("--cursor-guard") else {
            return nil
        }

        guard let parentPID = intArgument("--parent-pid", in: arguments),
              parentPID > 1 else {
            writeStandardError("MorphCursor cursor guard: missing or invalid --parent-pid.\n")
            return 64
        }

        let cancelPath = stringArgument("--cancel-file", in: arguments)
        let pollMilliseconds = max(10, intArgument("--poll-ms", in: arguments) ?? 50)
        let pollMicroseconds = UInt32(pollMilliseconds) * 1_000
        let fileManager = FileManager.default

        while true {
            if let cancelPath, fileManager.fileExists(atPath: cancelPath) {
                return 0
            }
            if getppid() != parentPID || parentIsGone(parentPID) {
                restoreCursorAfterAbnormalExit()
                return 0
            }
            usleep(pollMicroseconds)
        }
    }

    private func cleanupTemporaryFiles() {
        cancelFileURL = nil
        if let temporaryDirectoryURL {
            try? FileManager.default.removeItem(at: temporaryDirectoryURL)
            self.temporaryDirectoryURL = nil
        }
    }

    private static func parentIsGone(_ parentPID: Int32) -> Bool {
        if kill(parentPID, 0) == 0 {
            return false
        }
        return errno == ESRCH
    }

    private static func restoreCursorAfterAbnormalExit() {
        _ = CursorVisibilitySPI.setBackgroundCursorChangesEnabled(true)
        let probe = CursorVisibilitySPI.isVisible()
        if probe == true {
            _ = CursorVisibilitySPI.setBackgroundCursorChangesEnabled(false)
            return
        }

        let attempts = probe == nil ? 8 : 32
        let displays = activeDisplayIDs()
        for _ in 0..<attempts {
            for display in displays {
                _ = CGDisplayShowCursor(display)
            }
            if CursorVisibilitySPI.isVisible() == true {
                break
            }
            usleep(20_000)
        }
        _ = CursorVisibilitySPI.setBackgroundCursorChangesEnabled(false)
    }

    private static func activeDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return [CGMainDisplayID()]
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let status = displays.withUnsafeMutableBufferPointer { buffer in
            CGGetActiveDisplayList(count, buffer.baseAddress, &count)
        }
        guard status == .success else {
            return [CGMainDisplayID()]
        }
        return Array(displays.prefix(Int(count)))
    }

    private static func stringArgument(_ name: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name),
              arguments.indices.contains(index + 1) else {
            return nil
        }
        return arguments[index + 1]
    }

    private static func intArgument(_ name: String, in arguments: [String]) -> Int32? {
        stringArgument(name, in: arguments).flatMap(Int32.init)
    }

    private static func writeStandardError(_ message: String) {
        guard let data = message.data(using: .utf8) else {
            return
        }
        FileHandle.standardError.write(data)
    }
}
