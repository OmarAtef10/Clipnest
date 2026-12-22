import AppKit
import Carbon.HIToolbox

/// Presses ⌘V for the user. Needs the permission macOS calls "Accessibility" or "Device Control and Data Access".
enum Paster {
    /// Asks macOS each time. CGPreflightPostEventAccess would keep its answer from launch and miss a permission granted later.
    static var isAllowed: Bool { AXIsProcessTrusted() }

    static func askPermission() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// Removes this app's entry, which can be left over from an older build and look switched on without working, then asks again.
    static func resetPermission() {
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "Accessibility", AppInfo.id]
        reset.terminationHandler = { _ in DispatchQueue.main.async { askPermission() } }
        try? reset.run()
    }

    static func paste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyForV(), keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cgSessionEventTap)
        }
    }

    /// The key that means "v" while ⌘ is held, which differs between keyboard layouts.
    private static func keyForV() -> CGKeyCode {
        for latin in [false, true] {
            if let code = (0..<UInt16(128)).first(where: { KeyNames.character($0, modifiers: UInt32(cmdKey), latin: latin) == "v" }) { return code }
        }
        return CGKeyCode(kVK_ANSI_V)
    }
}
