import Foundation
import Carbon.HIToolbox

/// 使用 Carbon RegisterEventHotKey 注册全局热键 Option + Space
@MainActor
public final class HotKeyManager {
    public static let shared = HotKeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var callback: (() -> Void)?

    private init() {}

    public func registerOptionSpace(handler: @escaping () -> Void) {
        unregister()
        self.callback = handler

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            hotKeyEventHandler,
            1,
            &eventType,
            nil,
            &handlerRef
        )

        let hotKeyID = EventHotKeyID(signature: 0x4B534642, id: 1) // 'KSFB'
        RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
        callback = nil
    }

    fileprivate func trigger() {
        callback?()
    }
}

private let hotKeyEventHandler: EventHandlerUPP = { _, _, _ in
    Task { @MainActor in
        HotKeyManager.shared.trigger()
    }
    return noErr
}
