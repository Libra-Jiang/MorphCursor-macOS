import Foundation

private struct Options {
    var parentPID: pid_t
    var stagedApp: URL
    var destinationApp: URL
    var expectedVersion: String
    var previousVersion: String
    var relaunch: Bool

    init?(arguments: [String]) {
        var values: [String: String] = [:]
        var index = 1
        while index < arguments.count {
            let key = arguments[index]
            if key == "--relaunch" {
                values[key] = "1"
                index += 1
                continue
            }
            guard index + 1 < arguments.count else {
                return nil
            }
            values[key] = arguments[index + 1]
            index += 2
        }
        guard let pidText = values["--parent-pid"],
              let pid = pid_t(pidText),
              let staged = values["--staged-app"],
              let destination = values["--destination-app"],
              let expectedVersion = values["--expected-version"],
              let previousVersion = values["--previous-version"] else {
            return nil
        }
        parentPID = pid
        stagedApp = URL(fileURLWithPath: staged)
        destinationApp = URL(fileURLWithPath: destination)
        self.expectedVersion = expectedVersion
        self.previousVersion = previousVersion
        relaunch = values["--relaunch"] == "1"
    }
}

private let expectedBundleIdentifier = "com.librajiang.MorphCursor"

private func log(_ message: String) {
    let formatter = ISO8601DateFormatter()
    let line = "[\(formatter.string(from: Date()))] \(message)\n"
    let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/MorphCursor", isDirectory: true)
    try? FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )
    let file = directory.appendingPathComponent("updater.log")
    if !FileManager.default.fileExists(atPath: file.path) {
        try? line.write(to: file, atomically: true, encoding: .utf8)
        return
    }
    if let handle = try? FileHandle(forWritingTo: file) {
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
        try? handle.close()
    }
}

private func fail(_ message: String) -> Never {
    log("ERROR: \(message)")
    fputs("MorphCursorUpdater: \(message)\n", stderr)
    exit(1)
}

private func waitForExit(of pid: pid_t, timeout: TimeInterval = 90) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if kill(pid, 0) != 0, errno == ESRCH {
            return true
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    return false
}

private func bundleValue(
    _ key: String,
    in app: URL
) -> String? {
    let plist = app.appendingPathComponent("Contents/Info.plist")
    guard let data = try? Data(contentsOf: plist),
          let object = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
          ) as? [String: Any] else {
        return nil
    }
    return object[key] as? String
}

private func run(_ executable: String, _ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    } catch {
        log("Failed to run \(executable): \(error)")
        return -1
    }
}

guard let options = Options(arguments: CommandLine.arguments) else {
    fail("invalid arguments")
}

guard options.stagedApp.pathExtension == "app",
      options.destinationApp.pathExtension == "app" else {
    fail("staged and destination paths must be app bundles")
}

guard bundleValue("CFBundleIdentifier", in: options.stagedApp) == expectedBundleIdentifier,
      bundleValue("CFBundleIdentifier", in: options.destinationApp) == expectedBundleIdentifier else {
    fail("bundle identifier mismatch")
}

guard bundleValue("CFBundleShortVersionString", in: options.stagedApp) == options.expectedVersion else {
    fail("staged app version mismatch")
}

let signatureCheck = run(
    "/usr/bin/codesign",
    ["--verify", "--deep", "--strict", options.stagedApp.path]
)
guard signatureCheck == 0 else {
    fail("staged app signature verification failed")
}

guard waitForExit(of: options.parentPID) else {
    fail("parent process did not exit")
}

let fileManager = FileManager.default
let backup = options.destinationApp
    .deletingLastPathComponent()
    .appendingPathComponent(options.destinationApp.lastPathComponent + ".previous.bak")
let stagingCopy = options.destinationApp
    .deletingLastPathComponent()
    .appendingPathComponent(".MorphCursor-update-\(UUID().uuidString).app")

var movedOriginal = false
var installedReplacement = false

do {
    if fileManager.fileExists(atPath: backup.path) {
        try fileManager.removeItem(at: backup)
    }
    try fileManager.moveItem(at: options.destinationApp, to: backup)
    movedOriginal = true

    guard run("/usr/bin/ditto", [options.stagedApp.path, stagingCopy.path]) == 0 else {
        throw NSError(
            domain: "MorphCursorUpdater",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "ditto failed"]
        )
    }
    guard bundleValue("CFBundleShortVersionString", in: stagingCopy) == options.expectedVersion else {
        throw NSError(
            domain: "MorphCursorUpdater",
            code: 3,
            userInfo: [NSLocalizedDescriptionKey: "copied app version mismatch"]
        )
    }
    try fileManager.moveItem(at: stagingCopy, to: options.destinationApp)
    installedReplacement = true
    log("Installed \(options.expectedVersion) over \(options.previousVersion)")

    if options.relaunch {
        let open = run(
            "/usr/bin/open",
            [
                "-na", options.destinationApp.path,
                "--args", "--updated-from", options.previousVersion
            ]
        )
        if open != 0 {
            log("Warning: relaunch failed with status \(open)")
        }
    }
    exit(0)
} catch {
    log("Update failed: \(error). Rolling back.")
    if fileManager.fileExists(atPath: stagingCopy.path) {
        try? fileManager.removeItem(at: stagingCopy)
    }
    if installedReplacement {
        try? fileManager.removeItem(at: options.destinationApp)
    }
    if movedOriginal, fileManager.fileExists(atPath: backup.path) {
        try? fileManager.moveItem(at: backup, to: options.destinationApp)
    }
    if options.relaunch {
        _ = run(
            "/usr/bin/open",
            [
                "-na", options.destinationApp.path,
                "--args", "--update-failed", options.expectedVersion
            ]
        )
    }
    fail("installation failed and was rolled back")
}
