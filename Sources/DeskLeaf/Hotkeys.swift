import AppKit
import Carbon
import LeafCore

@MainActor
final class Hotkeys {
    private var registrations: [EventHotKeyRef] = []
    private var assignments: [UInt32: UUID] = [:]
    private var handler: EventHandlerRef?
    private let trigger: (UUID?) -> Void
    private var configuration: [Int: UUID] = [:]
    private var picker = -1
    private var useCommand = false
    private var failures: [String] = []
    static let labels = ["⌃⌥Space", "⌃⇧Space", "⌃⌥D"]

    init(trigger: @escaping (UUID?) -> Void) {
        self.trigger = trigger
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, pointer in
                guard let pointer, let event else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                let result = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
                guard result == noErr, key.signature == 0x444c4546 else { return OSStatus(eventNotHandledErr) }
                let instance = Unmanaged<Hotkeys>.fromOpaque(pointer).takeUnretainedValue()
                MainActor.assumeIsolated { instance.fire(key.id) }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    private func fire(_ id: UInt32) {
        if id == 0 { trigger(nil) } else if let page = assignments[id] { trigger(page) }
    }

    private func bind(_ code: Int, modifiers: Int, id: UInt32) -> Bool {
        var registration: EventHotKeyRef?
        let key = EventHotKeyID(signature: 0x444c4546, id: id)
        guard
            RegisterEventHotKey(
                UInt32(code), UInt32(modifiers), key, GetApplicationEventTarget(),
                0, &registration) == noErr, let registration
        else { return false }
        registrations.append(registration)
        return true
    }

    func refresh(_ state: Catalog) -> [String] {
        var requested = Dictionary(
            uniqueKeysWithValues: state.pages.compactMap { page in
                page.digit.map { ($0, page.id) }
            })
        requested[0] = Catalog.desktopID
        guard picker != state.shortcut || requested != configuration || useCommand != (state.commandDigits == true)
        else { return failures }
        useCommand = state.commandDigits == true
        registrations.forEach { UnregisterEventHotKey($0) }
        registrations.removeAll()
        assignments.removeAll()
        picker = state.shortcut
        configuration = requested
        failures.removeAll()
        let modifiers = controlKey | optionKey
        if !bind(
            picker == 2 ? kVK_ANSI_D : kVK_Space,
            modifiers: picker == 1 ? controlKey | shiftKey : modifiers, id: 0)
        {
            failures.append(Self.labels[picker])
        }
        let codes = [
            kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
            kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
        ]
        for (digit, page) in requested {
            if bind(codes[digit], modifiers: useCommand ? cmdKey : modifiers, id: UInt32(digit + 1)) {
                assignments[UInt32(digit + 1)] = page
            } else {
                failures.append("\(state.digitsPrefix)\(digit)")
            }
        }
        return failures
    }

    deinit {
        registrations.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
