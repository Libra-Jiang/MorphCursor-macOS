import ApplicationServices
import CoreGraphics
import Foundation

enum PermissionKind: Equatable {
    case accessibility
    case inputMonitoring

    var settingsURL: URL {
        switch self {
        case .accessibility:
            return URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            )!
        case .inputMonitoring:
            return URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
            )!
        }
    }

    var tccServiceName: String {
        switch self {
        case .accessibility:
            return "Accessibility"
        case .inputMonitoring:
            return "ListenEvent"
        }
    }

    var title: String {
        switch self {
        case .accessibility:
            return ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
                ? "设备控制和数据访问"
                : "辅助功能"
        case .inputMonitoring:
            return "输入监控"
        }
    }

    var detail: String {
        switch self {
        case .accessibility:
            return "辅助功能：AX 命中测试与全局按键监听"
        case .inputMonitoring:
            return "立即响应任意按键与点击；未授权时可回退轮询"
        }
    }

    var actionTitle: String {
        switch self {
        case .accessibility:
            return ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
                ? "打开设备控制和数据访问…"
                : "打开辅助功能…"
        case .inputMonitoring:
            return "打开输入监控…"
        }
    }
}

struct PermissionProbeResult: Equatable, Sendable {
    let accessibilityRuntime: Bool
    let inputMonitoringRuntime: Bool
    let accessibilityTCC: Bool
    let inputMonitoringTCC: Bool
}

enum PermissionProbe {
    static func runtimeTrust() -> (accessibility: Bool, inputMonitoring: Bool) {
        (
            AXIsProcessTrusted(),
            CGPreflightListenEventAccess()
        )
    }

    static func probe() -> PermissionProbeResult {
        let runtime = runtimeTrust()
        let accessibilityRuntime = runtime.accessibility
        let inputMonitoringRuntime = runtime.inputMonitoring
        if accessibilityRuntime && inputMonitoringRuntime {
            return PermissionProbeResult(
                accessibilityRuntime: true,
                inputMonitoringRuntime: true,
                accessibilityTCC: true,
                inputMonitoringTCC: true
            )
        }
        let granted = grantedServices()
        return PermissionProbeResult(
            accessibilityRuntime: accessibilityRuntime,
            inputMonitoringRuntime: inputMonitoringRuntime,
            accessibilityTCC: granted.contains(PermissionKind.accessibility.tccServiceName),
            inputMonitoringTCC: granted.contains(PermissionKind.inputMonitoring.tccServiceName)
        )
    }

    static func tccGranted(_ kind: PermissionKind) -> Bool {
        grantedServices().contains(kind.tccServiceName)
    }

    private static func grantedServices() -> Set<String> {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.librajiang.MorphCursor"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["list", "-b", bundleID]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            return []
        }
        let output = String(decoding: data, as: UTF8.self)
        var section = ""
        var granted: Set<String> = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line == "granted:" {
                section = "granted"
                continue
            }
            if line == "denied:" || line == "limited:" || line.hasSuffix(":") {
                section = line
                continue
            }
            if section == "granted", !line.isEmpty {
                granted.insert(line)
            }
        }
        return granted
    }
}
