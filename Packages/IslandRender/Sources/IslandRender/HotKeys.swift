import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts via Carbon `RegisterEventHotKey`: no Accessibility permission, no event
/// tap, and zero cost until the key is pressed.
@MainActor
public final class HotKeyCenter {
    public static let shared = HotKeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: @MainActor () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var installed = false

    public struct Token: Hashable, Sendable { let id: UInt32 }

    /// Registers `keyCode` + Carbon `modifiers` (e.g. `controlKey | optionKey`).
    @discardableResult
    public func register(keyCode: Int, modifiers: Int, handler: @escaping @MainActor () -> Void) -> Token? {
        installIfNeeded()
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x5A4E_5448), id: id) // 'ZNTH'
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hkID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return nil }
        refs[id] = ref
        handlers[id] = handler
        return Token(id: id)
    }

    public func unregister(_ token: Token?) {
        guard let token, let ref = refs.removeValue(forKey: token.id) else { return }
        UnregisterEventHotKey(ref)
        handlers[token.id] = nil
    }

    fileprivate func fire(_ id: UInt32) { handlers[id]?() }

    private func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            MainActor.assumeIsolated { HotKeyCenter.shared.fire(id) }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
