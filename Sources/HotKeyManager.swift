import Carbon
import Foundation

protocol HotKeyRegistering: AnyObject {
    var onTrigger: ((UUID) -> Void)? { get set }
    func registerAll(_ entries: [ShortcutEntry]) -> [UUID: OSStatus]
    func suspendAll()
    func resumeAll(with entries: [ShortcutEntry])
    func canRegister(_ combo: KeyCombo) -> Bool
}

final class HotKeyManager: HotKeyRegistering {
    private static let signature: OSType = 0x56534C4B // "VSLK"

    var onTrigger: ((UUID) -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var idToEntry: [UInt32: UUID] = [:]
    private var nextHotKeyID: UInt32 = 1
    private var isSuspended = false

    init() {
        installHandler()
    }

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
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
            guard status == noErr, hotKeyID.signature == HotKeyManager.signature else {
                return noErr
            }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            manager.handleHotKey(id: hotKeyID.id)
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    private func handleHotKey(id: UInt32) {
        guard !isSuspended, let entryID = idToEntry[id] else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onTrigger?(entryID)
        }
    }

    @discardableResult
    func registerAll(_ entries: [ShortcutEntry]) -> [UUID: OSStatus] {
        unregisterAll()
        isSuspended = false

        var failures: [UUID: OSStatus] = [:]
        for entry in entries where entry.isEnabled {
            guard let combo = entry.keyCombo, combo.isValidGlobalShortcut else { continue }
            let id = nextHotKeyID
            nextHotKeyID &+= 1
            if nextHotKeyID == 0 { nextHotKeyID = 1 }

            let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode,
                combo.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs[id] = ref
                idToEntry[id] = entry.id
            } else {
                failures[entry.id] = status
            }
        }
        return failures
    }

    func suspendAll() {
        isSuspended = true
        unregisterAll()
    }

    func resumeAll(with entries: [ShortcutEntry]) {
        isSuspended = false
        _ = registerAll(entries)
    }

    /// Probes whether macOS allows registering `combo` right now (intended while suspended or for a fresh combo).
    func canRegister(_ combo: KeyCombo) -> Bool {
        guard combo.isValidGlobalShortcut else { return false }
        let probeID = EventHotKeyID(signature: Self.signature, id: UInt32.max)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            probeID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if let ref {
            UnregisterEventHotKey(ref)
        }
        return status == noErr
    }

    private func unregisterAll() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        idToEntry.removeAll()
    }
}
