import AppKit
import Carbon.HIToolbox

/// The global shortcut. Normal shortcuts need no permission. Double-tapping ⌥ needs the paste permission.
final class HotKey {
    var onPress: () -> Void = {}
    private var reference: EventHotKeyRef?
    private var handlerInstalled = false
    private var monitors: [Any] = []
    private var pressedAt = 0.0, tappedAt = 0.0

    @discardableResult func register(_ shortcut: Shortcut) -> Bool {
        unregister()
        if shortcut.isDoubleTap {
            // Only watches the modifier keys, never what is typed.
            let watch: (NSEvent) -> Void = { [weak self] in self?.modifiersChanged($0) }
            if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: watch) { monitors.append(m) }
            if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { watch($0); return $0 }) { monitors.append(m) }
            return true
        }
        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
                Unmanaged<HotKey>.fromOpaque(me!).takeUnretainedValue().onPress()
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
            handlerInstalled = true
        }
        return RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x434E_5354, id: 1), GetApplicationEventTarget(), 0, &reference) == noErr
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private func modifiersChanged(_ event: NSEvent) {
        let held = event.modifierFlags.intersection([.option, .command, .control, .shift, .function])
        if held == .option {
            if event.timestamp - tappedAt < 0.35 { tappedAt = 0; pressedAt = 0; return onPress() }
            pressedAt = event.timestamp
        } else if held.isEmpty, pressedAt > 0, event.timestamp - pressedAt < 0.25 {
            tappedAt = event.timestamp
            pressedAt = 0
        } else {
            pressedAt = 0; tappedAt = 0
        }
    }
}

extension Shortcut {
    var keys: [String] {
        if isDoubleTap { return ["⌥", "⌥"] }
        let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { modifiers & UInt32($0.0) != 0 }.map(\.1)
        return symbols + [KeyNames.name(UInt16(keyCode))]
    }

    /// Nil unless ⌘, ⌥ or ⌃ is held, because a bare key would be taken away from every app.
    init?(_ event: NSEvent) {
        let pairs: [(NSEvent.ModifierFlags, Int)] = [(.command, cmdKey), (.option, optionKey), (.control, controlKey), (.shift, shiftKey)]
        guard !event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: pairs.reduce(0) { event.modifierFlags.contains($1.0) ? $0 | UInt32($1.1) : $0 })
    }
}

enum KeyNames {
    private static let special: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "esc", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
    static func name(_ code: UInt16) -> String { special[Int(code)] ?? character(code, modifiers: 0)?.uppercased() ?? "Key \(code)" }

    /// What a key types in the current layout, or in the nearest Latin layout when `latin` is set.
    static func character(_ code: UInt16, modifiers: UInt32, latin: Bool = false) -> String? {
        let source = latin ? TISCopyCurrentASCIICapableKeyboardLayoutInputSource() : TISCopyCurrentKeyboardLayoutInputSource()
        guard let source = source?.takeRetainedValue(), let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            var dead: UInt32 = 0, length = 0, characters = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), modifiers >> 8 & 0xFF, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &characters)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: characters, count: length)
        }
    }
}
