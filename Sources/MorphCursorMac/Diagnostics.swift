import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import MorphCursorCore

enum Diagnostics {
    private static let queue = DispatchQueue(label: "com.librajiang.MorphCursor.log")
    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/MorphCursor/morphcursor.log")
    }

    static func log(_ message: String) {
        queue.async {
            let directory = logURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            let line = "[\(formatter.string(from: Date()))] \(message)\n"
            if !FileManager.default.fileExists(atPath: logURL.path) {
                try? Data(line.utf8).write(to: logURL, options: .atomic)
                return
            }
            if let handle = try? FileHandle(forWritingTo: logURL) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(line.utf8))
                try? handle.close()
            }
        }
    }

    static var currentVersion: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "1.0.0"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}

enum DiagnosticsCLI {
    static func runIfRequested(arguments: [String] = CommandLine.arguments) -> Int32? {
        if arguments.contains("--diagnostics") {
            runDiagnostics()
            return 0
        }
        if arguments.contains("--self-test") {
            return runSelfTest() ? 0 : 1
        }
        return nil
    }

    private static func runDiagnostics() {
        let detector = CursorStateDetector()
        let detection = detector.detect(forceRefresh: true)
        let session = SessionStateDetector.current(forceRefresh: true)
        let surface = ProtectedSurfaceDetector().detectCurrent()
        let fullscreen = FullscreenDetector().detect(protectedSurfaceActive: surface != nil)
        let store = SettingsStore()
        let theme = MacCursorRouting.themeState(
            state: detection.state,
            fingerprint: detection.fingerprint,
            surface: surface,
            settings: store.load()
        )
        let startup = StartupRegistration()
        let output: [String: Any] = [
            "app": "MorphCursor",
            "version": Diagnostics.currentVersion,
            "build": Diagnostics.buildNumber,
            "bundlePath": Bundle.main.bundleURL.path,
            "os": ProcessInfo.processInfo.operatingSystemVersionString,
            "architecture": architecture(),
            "accessibilityTrusted": AXIsProcessTrusted(),
            "inputMonitoringTrusted": CGPreflightListenEventAccess(),
            "backgroundCursorControl": SystemCursorController.isBackgroundCursorControlAvailable,
            "cursorState": detection.state.rawValue,
            "cursorFingerprint": detection.fingerprint ?? "",
            "preferredCursor": session.isInteractive && !session.isSecureInputEnabled
                ? (theme?.rawValue ?? "Native") : "Native",
            "nativeCursorVisible": CursorVisibilitySPI.isVisible().map { $0 as Any } ?? NSNull(),
            "protectedSurfaceLayer": surface.map { $0.layer as Any } ?? NSNull(),
            "sessionOnConsole": session.isOnConsole,
            "sessionLoginDone": session.loginDone,
            "sessionLocked": session.isScreenLocked,
            "secureInputEnabled": session.isSecureInputEnabled,
            "protectedSurface": surface?.kind.rawValue ?? "",
            "fullscreenActive": fullscreen.isFullscreen,
            "settingsPath": store.userSettingsURL.path,
            "autoUpdateEnabled": store.autoUpdateEnabled,
            "startupRegistration": startup.status.rawValue
        ]
        let data = try? JSONSerialization.data(
            withJSONObject: output,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        print(String(decoding: data ?? Data(), as: UTF8.self))
    }

    private static func runSelfTest() -> Bool {
        var failures: [String] = []
        let current = "1.0.0"
        let releaseJSON = """
        {
          "tag_name": "v1.2.3",
          "draft": false,
          "prerelease": false,
          "body": "release notes",
          "assets": [{
            "name": "MorphCursor-1.2.3-macos-arm64.zip",
            "state": "uploaded",
            "size": 123,
            "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            "browser_download_url": "https://github.com/Libra-Jiang/MorphCursor-macOS/releases/download/v1.2.3/MorphCursor-1.2.3-macos-arm64.zip"
          }]
        }
        """
        do {
            let release = try UpdateService.parseRelease(
                data: Data(releaseJSON.utf8),
                currentVersion: current
            )
            if release?.version != "1.2.3" {
                failures.append("update parser did not accept valid release")
            }
            let same = try UpdateService.parseRelease(
                data: Data(releaseJSON.utf8),
                currentVersion: "1.2.3"
            )
            if same != nil {
                failures.append("update parser accepted non-newer release")
            }
            try UpdateService.validateDownloadURL(
                URL(string: "https://release-assets.githubusercontent.com/object")!
            )
        } catch {
            failures.append("update parser error: \(error)")
        }
        do {
            try UpdateService.validateDownloadURL(
                URL(string: "https://example.com/MorphCursor.zip")!
            )
            failures.append("download URL whitelist accepted example.com")
        } catch {
        }
        let store = SettingsStore()
        let settings = store.load().normalize()
        if !CursorSettings.isHexColor(settings.accentColor) {
            failures.append("settings accent color invalid")
        }
        let detector = CursorStateDetector()
        let state = detector.detectState(forceRefresh: true)
        let fingerprint = detector.currentFingerprint(forceRefresh: true)
        if failures.isEmpty {
            print("MorphCursor self-test: PASS")
            print(
                "version=\(Diagnostics.currentVersion) cursor=\(state.rawValue) fingerprint=\(fingerprint ?? "nil")"
            )
            return true
        }
        print("MorphCursor self-test: FAIL")
        failures.forEach { print("- \($0)") }
        return false
    }

    private static func architecture() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }
}
