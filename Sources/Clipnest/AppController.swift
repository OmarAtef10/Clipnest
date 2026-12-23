import AppKit
import ClipCore
import ServiceManagement
import SwiftUI

/// Puts the pieces together: watches the clipboard, listens for the shortcut and owns the windows.
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private(set) var settings: Settings!
    private(set) var store: Store!
    private(set) var panel: PanelController!
    private(set) var sounds: Sounds!
    let hotKey = HotKey()
    private let topEdge = TopEdge(), toast = Toast()
    private var statusItem: NSStatusItem?
    private var windows: [String: NSWindow] = [:]
    private let welcome = WelcomeModel(), settingsModel = SettingsModel()
    private var lastChange = -1
    private let saving = DispatchQueue(label: "saving", qos: .userInitiated)
    private var demo: Demo?

    func applicationDidFinishLaunching(_ note: Notification) {
        let demoFolder = CommandLine.arguments.firstIndex(of: "--demo").map { URL(fileURLWithPath: CommandLine.arguments[$0 + 1]) }
        if demoFolder == nil, NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.id).count > 1 { return NSApp.terminate(nil) }

        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(AppInfo.name)
        let folder = demoFolder ?? support
        settings = Settings(store: demoFolder == nil ? .standard : UserDefaults(suiteName: "local.clipnest.demo")!)
        sounds = Sounds(settings: settings)
        do {
            let trackers = Bundle.main.url(forResource: "trackers", withExtension: "json") ?? URL(fileURLWithPath: "shared/trackers.json")
            store = try Store(folder: folder)
            panel = PanelController(settings: settings, store: store, shelf: try Shelf(folder: folder.appendingPathComponent("shelf")),
                                    links: try LinkCleaner(json: Data(contentsOf: trackers)), sounds: sounds, toast: toast,
                                    board: demoFolder == nil ? .general : .withUniqueName())
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "\(AppInfo.name) can't open its history"
            alert.informativeText = "\(error.localizedDescription)\n\nThe files are in \(folder.path). Nothing was deleted."
            alert.runModal()
            return NSApp.terminate(nil)
        }
        panel.openSettings = { [weak self] in self?.panel.close(); self?.showSettings() }
        panel.didOpen = { [weak self] in self?.welcome.hasOpenedPanel = true }
        makeMenus()
        if demoFolder != nil { demo = Demo(app: self); return }

        // Asking for the state also tells macOS where this copy is. Without it, "Open at login" keeps pointing
        // to the old place after the app has been moved.
        _ = SMAppService.mainApp.status

        hotKey.onPress = { [weak self] in self?.panel.toggle() }
        applyShortcut()
        topEdge.onOpen = { [weak self] screen, byHover in if self?.panel.isShown == false { self?.panel.open(atTop: true, on: screen, byHover: byHover) } }
        topEdge.onDrag = { [weak self] screen in
            guard let panel = self?.panel else { return }
            if panel.isShown { panel.select(.shelf) } else { panel.open(atTop: true, tab: .shelf, on: screen, byDrag: true) }
        }
        topEdge.onDragEnd = { [weak self] in self?.panel.dragEnded() }
        topEdge.onDrop = { [weak self] in self?.panel.park($0) }
        applyTopEdge()

        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.checkClipboard() }.tolerance = 0.05
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.expire() }
        expire()
        if !settings.welcomed { showWelcome() }
    }

    // MARK: Clipboard

    private func checkClipboard() {
        let board = NSPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        let source = NSWorkspace.shared.frontmostApplication
        if let id = source?.bundleIdentifier, settings.excluded.contains(id) { return }
        switch ClipboardReader.read(board, sourceID: source?.bundleIdentifier, sourceName: source?.localizedName ?? "Unknown app") {
        case .skipped, .empty: break
        case .tooLarge: toast.show("Too large to keep (over 50 MB)", symbol: "shippingbox.fill")
        case .copy(let raw):
            saving.async {
                guard let draft = Draft(raw) else { return }
                do {
                    try self.store.save(draft)
                    DispatchQueue.main.async { self.panel.historyChanged() }
                } catch {
                    DispatchQueue.main.async { self.toast.show("Could not save that copy", symbol: "exclamationmark.triangle.fill") }
                }
            }
        }
    }

    func expire() {
        guard let days = settings.keep.days else { return }
        try? store.expire(before: Date().addingTimeInterval(-days * 86_400))
        panel.historyChanged()
    }

    // MARK: Settings that act at once

    @discardableResult func applyShortcut() -> Bool {
        let works = hotKey.register(settings.shortcut)
        settingsModel.shortcutFailed = !works
        return works
    }
    func applyTopEdge() { settings.usesTopEdge ? topEdge.start() : topEdge.stop() }

    // MARK: Menus and windows

    private func makeMenus() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: AppInfo.name)
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Clipboard", action: #selector(openPanel), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(AppInfo.name)", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        // Never visible, but it is what makes ⌘C, ⌘V and ⌘A work in the search field and ⌘W in the windows.
        let main = NSMenu(), edit = NSMenu(title: "Edit"), window = NSMenu(title: "Window")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        for m in [NSMenu(), edit, window] { let holder = NSMenuItem(); holder.submenu = m; main.addItem(holder) }
        NSApp.mainMenu = main
    }

    /// The menu needs a moment to close before the panel can take the keyboard.
    @objc private func openPanel() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if !self.panel.isShown { self.panel.toggle() } } }

    @objc func showSettings() { show("settings", size: CGSize(width: 680, height: 500)) { SettingsView(app: self, settings: self.settings, model: self.settingsModel) } }
    func showWelcome() { show("welcome", size: CGSize(width: 560, height: 470)) { WelcomeView(app: self, settings: self.settings, model: self.welcome) } }
    func finishWelcome() { settings.welcomed = true; windows["welcome"]?.close() }

    private func show(_ name: String, size: CGSize, content: () -> some View) {
        let window = windows[name] ?? {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.title = "\(AppInfo.name) \(name)"
            w.appearance = NSAppearance(named: .darkAqua)
            w.delegate = self
            w.contentView = NSHostingView(rootView: content().frame(width: size.width, height: size.height))
            w.center()
            windows[name] = w
            return w
        }()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ note: Notification) {
        settingsModel.stopRecording(app: self)
        if (note.object as? NSWindow) === windows["welcome"] { settings.welcomed = true }
    }
    func window(_ name: String) -> NSWindow? { windows[name] }
    func setWelcomePage(_ page: Int) { welcome.page = page }
    func setSettingsPage(_ page: SettingsPage) { settingsModel.page = page }
}
