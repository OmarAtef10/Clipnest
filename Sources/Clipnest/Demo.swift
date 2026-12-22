import AppKit
import ClipCore
import SwiftUI

/// `--demo <folder>` shows every screen with made-up clips and saves a picture of each, for checking the design and for the README.
/// It uses its own folder and settings and never touches the real clipboard or history.
final class Demo {
    private let app: AppController
    private let folder: URL
    init(app: AppController) {
        self.app = app
        folder = app.store.folder
        Task { @MainActor in
            do { try fill() } catch { print("demo failed: \(error)") }
            await run()
            NSApp.terminate(nil)
        }
    }

    private func fill() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func add(_ values: [String: Data], _ app: (String, String), minutes: Double) throws -> Int64 {
            board.clearContents()
            let item = NSPasteboardItem()
            for (type, data) in values { item.setData(data, forType: .init(type)) }
            board.writeObjects([item])
            guard case .copy(let raw) = ClipboardReader.read(board, sourceID: app.0, sourceName: app.1, now: Date().addingTimeInterval(-minutes * 60)), let draft = Draft(raw) else { return 0 }
            return try self.app.store.save(draft)
        }
        func text(_ s: String, _ app: (String, String), _ minutes: Double) throws -> Int64 { try add(["public.utf8-plain-text": Data(s.utf8)], app, minutes: minutes) }
        let safari = ("com.apple.Safari", "Safari"), mail = ("com.apple.mail", "Mail"), notes = ("com.apple.Notes", "Notes"), terminal = ("com.apple.Terminal", "Terminal"), messages = ("com.apple.MobileSMS", "Messages")
        for i in 1...14 { _ = try text("Older note number \(i)", notes, Double(300 + i * 400)) }
        let pin = try text("Kind regards, Sam", mail, 4000)
        let often = try text("On my way, 5 minutes!", messages, 2000)
        _ = try text("git rebase -i HEAD~3", terminal, 95)
        _ = try text("Lunch with Anna on 14 March at 12:30, call +1 (555) 010-9999 or write to anna@example.com", mail, 60)
        _ = try add(["public.file-url": Data("file:///System/Library/CoreServices/Finder.app".utf8)], ("com.apple.finder", "Finder"), minutes: 41)
        let picture = NSImage(size: NSSize(width: 960, height: 600), flipped: false) { r in
            NSGradient(colors: [.systemIndigo, .systemPink, .systemOrange])!.draw(in: r, angle: 35)
            NSColor.white.withAlphaComponent(0.85).setFill(); NSBezierPath(ovalIn: NSRect(x: 640, y: 330, width: 150, height: 150)).fill()
            return true
        }
        _ = try add(["public.tiff": picture.tiffRepresentation!], safari, minutes: 22)
        _ = try text("#3F8CFF", ("com.apple.Preview", "Preview"), 16)
        _ = try text("Can you send me the address again?", messages, 8)
        _ = try text("https://example.com/shoes?utm_source=mail&utm_campaign=spring&size=42&fbclid=IwAR0", safari, 0.3)
        try app.store.setPinned(pin, true)
        for _ in 0..<14 { try app.store.countPaste(often) }
    }

    @MainActor private func run() async {
        let c = app.panel!, m = c.model, store = app.store!
        app.settings.glass = false
        app.settings.pastesOnSelect = false
        c.followsPointer = false
        func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func shoot(_ name: String, _ window: NSWindow?) {
            guard let view = window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        }
        func check(_ ok: Bool, _ name: String) { print(ok ? "PASS " : "FAIL ", name); fflush(stdout) }
        func preview(_ name: String, _ matches: (Clip) -> Bool) async { m.selected = m.clips.firstIndex(where: matches) ?? 0; c.showPreview(); await pause(420); shoot("preview-\(name)", c.previewPanel) }
        func press(_ key: Int, _ characters: String = "", _ flags: NSEvent.ModifierFlags = []) async {
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.panel.windowNumber,
                                        context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(key)) { c.panel.sendEvent(e) }
            await pause(60)
        }

        // How it looks
        var times: [Double] = []
        for _ in 0..<6 {
            let start = CACurrentMediaTime()
            c.open(atTop: false); c.panel.displayIfNeeded(); CATransaction.flush()
            times.append((CACurrentMediaTime() - start) * 1000)
            await pause(120); c.close(); await pause(180)
        }
        check(times.allSatisfy { $0 < 100 }, "opens in under 100 ms: " + times.map { String(format: "%.0f", $0) }.joined(separator: ", "))
        c.open(atTop: false); await pause(60); shoot("opening", c.panel); await pause(600); shoot("history", c.panel)
        m.isMouseDriven = true; m.selected = 2; await pause(350); shoot("pointed", c.panel); m.isMouseDriven = false; m.selected = 0
        for (name, kind) in [("link", ClipKind.link), ("image", .image), ("color", .color), ("file", .file)] { await preview(name) { $0.kind == kind } }
        await preview("text") { $0.title.contains("Anna") }
        c.hidePreview(); await pause(200)

        // How it reacts to keys
        // A real click elsewhere takes the keyboard away, as it should. So it is asked for again right before looking.
        let click = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown), had = c.panel.isKeyWindow
        c.panel.makeKey(); await pause(40)
        check(c.panel.isKeyWindow, "the panel takes the keyboard" + (had ? "" : " (it was lost, last real click \(String(format: "%.1f", click)) s before)"))
        check(!NSRunningApplication.current.isActive, "the app in front stays in front (\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"))")
        m.selected = 0
        await press(125); await press(125); await press(126)
        check(m.selected == 1, "arrow keys move the selection")
        await press(49, " "); check(c.previewModel.isOpen, "space opens the preview")
        await press(125); check(c.previewModel.clip == m.selectedClip, "the preview follows the selection")
        await press(53); check(!c.previewModel.isOpen && c.isShown, "esc closes the preview first")
        for (key, letter) in [(45, "n"), (31, "o"), (17, "t"), (14, "e"), (49, " "), (18, "1")] { await press(key, letter) }
        check(m.search == "note 1", "typing searches, including space and digits (\(m.search))")
        await press(51, "\u{7f}"); await press(51, "\u{7f}"); await pause(400); shoot("search", c.panel)
        check(m.search == "note" && m.clips.count == 14 && m.selected == 0, "deleting widens the search again")
        await press(6, "z"); await pause(400); shoot("no-match", c.panel); check(m.clips.isEmpty, "no match shows an empty list")
        await press(53); check(m.search.isEmpty && c.isShown, "esc clears the search first")
        c.filter(.code); check(m.clips.map(\.title) == ["git rebase -i HEAD~3"], "the code filter shows only code"); c.filter(nil)
        await press(48); await pause(400); shoot("pinned", c.panel); check(m.tab == .pinned && m.clips.count == 2, "tab goes to the pins, with frequently used clips")
        let often = m.clips[1]; c.togglePin(often); check(m.sections.count == 1 && m.clips.allSatisfy(\.isPinned), "a star pins a clip"); c.togglePin(m.clips.first { $0.id == often.id }!)
        await press(48); await pause(400); shoot("shelf-empty", c.panel); check(m.tab == .shelf, "tab goes on to the shelf")
        c.park(["/System/Library/CoreServices/SystemVersion.plist", "/usr/share/dict/README", "/System/Library/CoreServices/DefaultDesktop.heic"].map { URL(fileURLWithPath: $0) })
        await pause(1100); shoot("shelf", c.panel); check(m.shelf.count >= 2, "files can be parked")
        c.emptyShelf(); check(m.shelf.isEmpty, "the shelf can be emptied")
        await press(48); check(m.tab == .history, "tab goes back to the history")
        let third = m.clips[2], count = (try? store.count()) ?? 0
        await press(20, "3"); await pause(400)
        check(!c.isShown && !c.panel.isVisible && c.lastPicked == third.title, "3 picks the third clip and closes")

        // Pasting. The key press for the other app is replaced by a stopwatch.
        var pastedAt: [Double] = []
        c.canPaste = { true }
        c.paste = { pastedAt.append(CACurrentMediaTime()) }
        app.settings.pastesOnSelect = true
        var delays: [Double] = []
        for (animation, sound) in [(true, true), (false, true), (true, false), (false, false)] {
            (app.settings.animatesPaste, app.settings.playsSound) = (animation, sound)
            let soundsBefore = app.sounds.played, pastesBefore = pastedAt.count
            c.open(atTop: false); await pause(300)
            let start = CACurrentMediaTime()
            await press(36, "\r")
            let flew = c.effect.window.isVisible
            await pause(900)
            check(pastedAt.count == pastesBefore + 1 && flew == animation && app.sounds.played == soundsBefore + (sound ? 1 : 0) && !c.effect.window.isVisible,
                  "pastes once with animation \(animation ? "on" : "off") and sound \(sound ? "on" : "off")")
            delays.append(((pastedAt.last ?? 0) - start) * 1000)
        }
        check(abs(delays[0] - delays[3]) < 40, "the effects do not slow pasting down (\(delays.map { String(format: "%.0f", $0) }.joined(separator: ", ")) ms)")
        (app.settings.pastesOnSelect, app.settings.animatesPaste, app.settings.playsSound) = (false, true, true)
        if let link = m.clips.first(where: { $0.kind == .link }), let area = NSScreen.main?.visibleFrame {
            c.effect.play(link, image: nil, from: NSPoint(x: area.midX - 170, y: area.midY + 110), to: NSPoint(x: area.midX + 170, y: area.midY - 60)) {}
            await pause(90); shoot("paste-1", c.effect.window); await pause(125); shoot("paste-2", c.effect.window); await pause(170); shoot("paste-3", c.effect.window)
            await pause(700)
        }
        c.open(atTop: false); await pause(300)
        c.delete(m.clips[3]); check((try? store.count()) == count - 1, "a clip can be deleted")
        c.clearHistory(); check((try? store.count()) == count - 1, "one click on clear only asks")
        c.clearHistory(); check(m.clips.count == 1 && m.clips[0].isPinned, "the second click clears, and pins stay")
        await press(53); await pause(300); check(!c.panel.isVisible, "esc closes the panel")
        try? fill(); c.open(atTop: true); await pause(700); shoot("top", c.panel); c.close(); await pause(250)

        for page in SettingsPage.allCases { app.setSettingsPage(page); app.showSettings(); await pause(330); shoot("settings-\(page.rawValue.lowercased())", app.window("settings")) }
        app.window("settings")?.close()

        // The text cursor, looked up in a window whose real cursor position is known.
        let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
        let window = NSWindow(contentRect: NSRect(x: 300, y: 400, width: 300, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = field
        field.string = "The cursor is after this word"
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); window.makeFirstResponder(field)
        await pause(250)
        let me = getpid()
        for (place, location) in [("end", field.string.utf16.count), ("middle", 10), ("start", 0)] {
            field.setSelectedRange(NSRange(location: location, length: 0))
            await pause(60)
            let real = field.firstRect(forCharacterRange: field.selectedRange(), actualRange: nil)
            let found = await Task.detached { TextCursor.find(in: me) }.value
            check(found.map { abs($0.x - real.minX) < 3 && abs($0.y - real.midY) < 3 } ?? false, "finds the text cursor at the \(place) of a text")
        }
        window.close()
        for page in 0..<3 { app.setWelcomePage(page); app.showWelcome(); await pause(page == 0 ? 1900 : 420); shoot("welcome-\(page)", app.window("welcome")) }
        print("demo done")
        fflush(stdout)
    }
}
