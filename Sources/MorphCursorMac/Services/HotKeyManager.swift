import Carbon.HIToolbox
import Foundation

public struct HotKey: Equatable, Sendable {
    public let keyCode: UInt32
    public let modifiers: UInt32
    public let displayString: String?

    public init(keyCode: UInt32, modifiers: UInt32, displayString: String? = nil) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.displayString = displayString
    }

    public static let pauseDefault = HotKey(
        keyCode: UInt32(kVK_ANSI_M),
        modifiers: UInt32(controlKey | optionKey),
        displayString: "⌃⌥M"
    )
}

public final class HotKeyManager {
    public static let pauseHotKey = HotKey.pauseDefault

    public var onPressed: (() -> Void)?
    public private(set) var currentHotKey: HotKey?
    public private(set) var lastStatus: OSStatus?

    private static let signature: OSType = 0x4D435253
    private static let identifier: UInt32 = 1

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    public init() {}

    deinit {
        unregister()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    public var isRegistered: Bool {
        hotKeyRef != nil
    }

    @discardableResult
    public func registerDefaultPauseHotKey() -> Bool {
        register(Self.pauseHotKey)
    }

    @discardableResult
    public func register(_ hotKey: HotKey) -> Bool {
        unregister()
        guard installHandlerIfNeeded() else {
            return false
        }

        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: Self.identifier)
        let status = RegisterEventHotKey(
            hotKey.keyCode,
            hotKey.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &reference
        )
        lastStatus = status
        guard status == noErr, let reference else {
            currentHotKey = nil
            return false
        }
        hotKeyRef = reference
        currentHotKey = hotKey
        return true
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        currentHotKey = nil
    }

    private func installHandlerIfNeeded() -> Bool {
        if eventHandlerRef != nil {
            return true
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else {
                return OSStatus(eventNotHandledErr)
            }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr else {
                return status
            }
            manager.receiveHotKey(hotKeyID)
            return noErr
        }

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
        lastStatus = status
        return status == noErr
    }

    private func receiveHotKey(_ hotKeyID: EventHotKeyID) {
        guard hotKeyID.signature == Self.signature,
              hotKeyID.id == Self.identifier,
              isRegistered else {
            return
        }
        if Thread.isMainThread {
            onPressed?()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.onPressed?()
            }
        }
    }
}
