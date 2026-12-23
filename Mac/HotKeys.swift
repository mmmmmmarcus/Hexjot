import AppKit
import Carbon

/// A system-wide keyboard shortcut, stored as Carbon's key code and modifier flags.
struct HotKey: Equatable {
    var keyCode: Int
    var modifiers: Int
    /// The key's label as it was typed, such as "." or "N". Nil for shortcuts saved before labels were kept.
    var label: String?

    static let defaultOpen = HotKey(keyCode: kVK_ANSI_Period, modifiers: controlKey | optionKey | cmdKey, label: ".")

    var displayString: String {
        var text = ""
        if modifiers & controlKey != 0 { text += "⌃" }
        if modifiers & optionKey != 0 { text += "⌥" }
        if modifiers & shiftKey != 0 { text += "⇧" }
        if modifiers & cmdKey != 0 { text += "⌘" }
        return text + (Self.specialKeys[keyCode] ?? label?.uppercased() ?? "Key \(keyCode)")
    }

    private static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_Period: ".",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// Reads a key press for the recorder. Nil for a key that cannot be a global shortcut on its own:
    /// one without Command, Option or Control, unless it is a function key.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers = 0
        if flags.contains(.command) { modifiers |= cmdKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        let code = Int(event.keyCode)
        let isFunctionKey = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                             kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19,
                             kVK_F20].contains(code)
        guard modifiers & (cmdKey | optionKey | controlKey) != 0 || isFunctionKey else { return nil }
        self.init(keyCode: code, modifiers: modifiers, label: event.charactersIgnoringModifiers)
    }

    init(keyCode: Int, modifiers: Int, label: String?) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    init?(dictionary: [String: Any]?) {
        guard let dictionary, let code = dictionary["carbonKeyCode"] as? Int,
              let modifiers = dictionary["carbonModifiers"] as? Int else { return nil }
        self.init(keyCode: code, modifiers: modifiers, label: dictionary["label"] as? String)
    }

    var dictionary: [String: Any] {
        var value: [String: Any] = ["carbonKeyCode": keyCode, "carbonModifiers": modifiers]
        if let label { value["label"] = label }
        return value
    }
}

/// The global shortcut shows or hides the Notes window.
@MainActor
final class HotKeyCenter: ObservableObject {
    static let openKey = "shortcut.open"
    private static let signature: OSType = 0x4A4F5452

    @Published private(set) var open: HotKey
    /// Set when macOS refused the shortcut, usually because another app already uses it.
    @Published private(set) var registrationFailed = false

    var onToggle: () -> Void = {}

    private let defaults: UserDefaults
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        open = HotKey(dictionary: defaults.dictionary(forKey: Self.openKey)) ?? .defaultOpen
    }

    func start() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == HotKeyCenter.signature, key.id == 1 else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated {
                let center = Unmanaged<HotKeyCenter>.fromOpaque(context).takeUnretainedValue()
                center.onToggle()
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        register()
    }

    func suspend() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    func resume() {
        if ref == nil { register() }
    }

    /// Saves and registers `key`. A shortcut macOS refuses is not kept; the previous one comes back.
    func set(_ key: HotKey) {
        let previous = open
        open = key
        if register() {
            defaults.set(key.dictionary, forKey: Self.openKey)
        } else {
            open = previous
            register()
            registrationFailed = true
        }
    }

    func resetToDefault() {
        set(.defaultOpen)
    }

    @discardableResult
    private func register() -> Bool {
        suspend()
        registrationFailed = false
        let status = RegisterEventHotKey(UInt32(open.keyCode), UInt32(open.modifiers),
            EventHotKeyID(signature: Self.signature, id: 1), GetApplicationEventTarget(), 0, &ref)
        return status == noErr && ref != nil
    }
}
