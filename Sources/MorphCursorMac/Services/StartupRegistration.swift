import Foundation
import ServiceManagement

public enum StartupRegistrationStatus: String, Equatable, Sendable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound
    case unknown
}

public enum StartupRegistrationError: Error, Equatable, LocalizedError {
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case let .failed(message):
            return "Unable to update launch at login: \(message)"
        }
    }
}

public final class StartupRegistration {
    public init() {}

    public var status: StartupRegistrationStatus {
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .notRegistered:
            return .notRegistered
        case .requiresApproval:
            return .requiresApproval
        case .notFound:
            return .notFound
        @unknown default:
            return .unknown
        }
    }

    public var isEnabled: Bool {
        status == .enabled
    }

    public var requiresApproval: Bool {
        status == .requiresApproval
    }

    @discardableResult
    public func setEnabled(_ enabled: Bool) throws -> StartupRegistrationStatus {
        let current = status
        if enabled {
            if current == .enabled || current == .requiresApproval {
                return current
            }
            do {
                try SMAppService.mainApp.register()
            } catch {
                throw StartupRegistrationError.failed(error.localizedDescription)
            }
        } else {
            if current == .notRegistered || current == .notFound {
                return current
            }
            do {
                try SMAppService.mainApp.unregister()
            } catch {
                throw StartupRegistrationError.failed(error.localizedDescription)
            }
        }
        return status
    }

    public func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
