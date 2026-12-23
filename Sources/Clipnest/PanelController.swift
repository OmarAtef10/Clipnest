import AppKit
import Carbon.HIToolbox
import ClipCore
import SwiftUI

/// Opens and closes the panel and turns keys and clicks into actions.
final class PanelController {
    static let pinnedTitle = "Pinned", frequentTitle = "Frequently used"

    let model = PanelModel(), previewModel = PreviewModel()
    let settings: Settings
    let toast: Toast
    weak var searchField: NSTextField?
    var openSettings: () -> Void = {}
    var didOpen: () -> Void = {}

    /// Where picked clips go. The demo uses a private one.
    private let board: NSPasteboard
    private let store: Store, shelf: Shelf, links: LinkCleaner, sounds: Sounds
    private(set) var panel: FloatingPanel!
    private(set) var previewPanel: FloatingPanel!
    private(set) var isShown = false
    private(set) var lastPicked: String?
    let effect = PasteEffect()
    /// Where each visible row is inside the window, so a clip can take off from its own row.
    var rowFrames: [Int: CGRect] = [:]
    private var pasteTarget: NSPoint?
    /// The demo replaces these, so it never presses keys in another app.
    var canPaste: () -> Bool = { Paster.isAllowed }
    var paste: () -> Void = Paster.paste
    /// Off in the demo, so the real mouse cannot disturb its checks.
    var followsPointer = true { didSet { panel.ignoresMouseEvents = !followsPointer; previewPanel.ignoresMouseEvents = !followsPointer } }
    private var generation = 0
    private var limit = 200
    private var lastPointer = NSPoint.zero
    private var openedByHover = false, openedByDrag = false
    private var screen = NSScreen.main
    private var isPressed = false

    init(settings: Settings, store: Store, shelf: Shelf, links: LinkCleaner, sounds: Sounds, toast: Toast, board: NSPasteboard = .general) {
        (self.settings, self.store, self.shelf, self.links, self.sounds, self.toast, self.board) = (settings, store, shelf, links, sounds, toast, board)
        panel = FloatingPanel(content: PanelRoot(c: self), takesKeys: true)
        previewPanel = FloatingPanel(content: PreviewRoot(model: previewModel, settings: settings) { [weak self] in self?.copy($0) }, takesKeys: false)
        panel.onEvent = { [weak self] in self?.handle($0) ?? false }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in self?.clickedAway() }
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.clickedAway() }
    }

    /// Runs a change to the saved history and tells the user if it failed.
    private func attempt<T>(_ work: () throws -> T) -> T? {
        do { return try work() } catch {
            toast.show(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
            return nil
        }
    }

    // MARK: Opening and closing

    func toggle() { isShown ? close() : open(atTop: settings.opensAtTop && settings.usesTopEdge) }

    func open(atTop: Bool, tab: PanelTab = .history, on wanted: NSScreen? = nil, byHover: Bool = false, byDrag: Bool = false) {
        generation += 1
        let mine = generation, mouse = NSEvent.mouseLocation
        guard let screen = wanted ?? NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        self.screen = screen
        (isShown, openedByHover, openedByDrag, lastPointer) = (true, byHover, byDrag, mouse)

        findPasteTarget()
        sounds.prepare()
        rowFrames = [:]

        model.isOpen = false
        model.isAtTop = atTop
        model.notch = atTop ? screen.notchSize : .zero
        model.tab = tab
        (model.search, model.filter, model.selected, model.isMouseDriven, model.isConfirmingClear, limit) = ("", nil, 0, false, false, 200)
        model.listStart += 1
        reload()

        var size = settings.size.size
        let margin = PanelRoot.margin
        if atTop {
            size.height += model.notch.height
            model.size = size
            let width = size.width + 2 * (PanelRoot.shoulder + margin)
            panel.setFrame(NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - size.height - margin, width: width, height: size.height + margin), display: false)
        } else {
            size.height = min(size.height + settings.extraHeight, screen.visibleFrame.height - 2 * Placement.edge)
            model.size = size
            let place = Placement.panel(size: size, pointer: mouse, visible: screen.visibleFrame)
            model.anchor = place.anchor
            panel.setFrame(NSRect(origin: place.origin, size: size).insetBy(dx: -margin, dy: -margin), display: false)
        }
        // A file being dragged must not lose its app's attention, so the keyboard stays where it is.
        if byDrag { panel.orderFrontRegardless() } else { panel.makeKeyAndOrderFront(nil) }
        panel.makeFirstResponder(nil)
        DispatchQueue.main.async {
            guard mine == self.generation else { return }
            withAnimation(atTop ? Motion.topOpen : Motion.open) { self.model.isOpen = true }
            self.didOpen()
        }
    }

    func close(then next: (() -> Void)? = nil) {
        guard isShown else { next?(); return }
        isShown = false
        generation += 1
        let mine = generation
        hidePreview()
        withAnimation(Motion.close) { model.isOpen = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.closeTime) {
            if mine == self.generation { self.panel.orderOut(nil) }
            next?()
        }
    }

    /// The shelf stays open while files are collected. Everything else closes when attention goes elsewhere.
    private func clickedAway() { if isShown, followsPointer, model.tab != .shelf { close() } }

    /// Opened by hovering, so it closes again when the pointer leaves.
    func pointerChanged(inside: Bool) {
        guard openedByHover, !inside, isShown else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if self.isShown, self.openedByHover, !self.previewModel.isOpen, !self.panel.frame.contains(NSEvent.mouseLocation) { self.close() }
        }
    }

    func dragEnded() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if self.isShown, self.openedByDrag { self.close() } }
    }

    // MARK: Content

    func reload(animated: Bool = false) {
        let keep = model.selected > 0 ? model.selectedClip?.id : nil
        let groups: [(String?, [Clip])] = attempt {
            let pinned = try store.pinned(kind: model.filter, search: model.search)
            switch model.tab {
            case .history:
                let recent = try store.recent(kind: model.filter, search: model.search, limit: limit)
                return [(Self.pinnedTitle, pinned), (pinned.isEmpty ? nil : "Recent", recent)]
            case .pinned:
                return [(Self.pinnedTitle, pinned), (Self.frequentTitle, try store.frequent(search: model.search).filter { model.filter == nil || $0.kind == model.filter })]
            case .shelf: return []
            }
        } ?? []
        let update = {
            self.model.now = Date()
            self.model.total = (try? self.store.count()) ?? 0
            self.model.shelf = self.shelf.files()
            self.model.show(groups)
            self.model.selected = keep.flatMap { id in self.model.clips.firstIndex { $0.id == id } } ?? min(self.model.selected, max(0, self.model.clips.count - 1))
        }
        if animated { withAnimation(Motion.slide, update) } else { update() }
        if previewModel.isOpen { showPreview() }
    }

    func historyChanged() { if isShown { reload(animated: true) } }

    func select(_ tab: PanelTab) {
        guard tab != model.tab else { return }
        openedByHover = false
        hidePreview()
        model.movesForward = tab.rawValue > model.tab.rawValue
        withAnimation(Motion.slide) {
            model.tab = tab
            (model.filter, model.search, model.selected, model.isConfirmingClear) = (nil, "", 0, false)
            reload()
        }
        panel.makeFirstResponder(nil)
    }

    func search(_ text: String) { model.search = text; model.selected = 0; limit = 200; reload(animated: true); model.listStart += 1 }
    func clearSearch() { search(""); panel.makeFirstResponder(nil) }
    func filter(_ kind: ClipKind?) { withAnimation(Motion.slide) { model.filter = kind; model.selected = 0; limit = 200; reload() }; model.listStart += 1 }

    func rowAppeared(_ index: Int) {
        guard model.tab == .history, index >= limit - 20, index < limit else { return }
        limit += 200
        DispatchQueue.main.async { self.reload() }
    }

    func imageURL(of clip: Clip) -> URL? { store.imageURL(of: clip) }

    // MARK: Actions

    func pick(_ index: Int) {
        guard isShown, model.clips.indices.contains(index) else { return }
        let clip = model.clips[index]
        guard let formats = attempt({ try store.formats(of: clip.id) }), !formats.isEmpty else {
            toast.show("This clip can no longer be read", symbol: "exclamationmark.triangle.fill")
            return
        }
        ClipboardReader.write(formats, to: board)
        lastPicked = clip.title
        _ = attempt { try store.countPaste(clip.id) }
        let pastes = settings.pastesOnSelect && canPaste(), animates = pastes && settings.animatesPaste
        if animates {
            // The clip takes off while the panel closes and lands just as the text appears.
            effect.play(clip, image: store.imageURL(of: clip), from: takeOff(index), to: pasteTarget ?? NSEvent.mouseLocation) { self.sounds.pasted() }
        }
        close {
            if pastes {
                // The app in front gets the keyboard back once the panel is gone.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                    self.paste()
                    if !animates { self.sounds.pasted() }
                }
            } else {
                self.sounds.pasted()
                self.toast.show("Copied, press ⌘V", symbol: "checkmark.circle.fill")
            }
        }
    }

    /// Asked while the panel opens, because by the time a clip is picked the answer has to be there.
    private func findPasteTarget() {
        pasteTarget = nil
        // Looking into another app without the permission would make macOS ask for it.
        guard settings.animatesPaste, settings.pastesOnSelect, Paster.isAllowed, let app = NSWorkspace.shared.frontmostApplication else { return }
        let mine = generation
        DispatchQueue.global(qos: .userInitiated).async {
            let point = TextCursor.find(in: app.processIdentifier)
            DispatchQueue.main.async { if mine == self.generation { self.pasteTarget = point } }
        }
    }

    private func takeOff(_ index: Int) -> NSPoint {
        guard let row = rowFrames[index] else { return NSEvent.mouseLocation }
        return NSPoint(x: panel.frame.minX + row.minX + 120, y: panel.frame.maxY - row.midY)
    }

    /// For the button in the settings.
    func tryEffects(from start: NSPoint) {
        guard let clip = (try? store.recent(limit: 1))?.first ?? (try? store.pinned())?.first else { return sounds.pasted() }
        guard settings.animatesPaste else { return sounds.pasted() }
        effect.play(clip, image: store.imageURL(of: clip), from: start, to: NSPoint(x: start.x + 210, y: start.y - 130)) { self.sounds.pasted() }
    }

    func copy(_ text: String) { ClipboardReader.write(text, to: board); sounds.pasted() }

    func togglePin(_ clip: Clip) { _ = attempt { try store.setPinned(clip.id, !clip.isPinned) }; reload(animated: true) }
    func unpinAll() { _ = attempt { try store.unpinAll() }; reload(animated: true) }
    func delete(_ clip: Clip) { _ = attempt { try store.delete(clip.id) }; reload(animated: true) }

    /// Asks once more in the same place, because cleared clips cannot be brought back.
    func clearHistory() {
        guard model.isConfirmingClear else {
            model.isConfirmingClear = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.model.isConfirmingClear = false }
            return
        }
        model.isConfirmingClear = false
        _ = attempt { try store.clear() }
        reload(animated: true)
    }

    func park(_ files: [URL]) {
        openedByDrag = false
        let shelf = shelf
        DispatchQueue.global(qos: .userInitiated).async {
            let failed = files.filter { (try? shelf.add($0)) == nil }
            DispatchQueue.main.async {
                self.model.shelf = shelf.files()
                self.sounds.tap()
                if let first = failed.first { self.toast.show("Could not park \(first.lastPathComponent)", symbol: "exclamationmark.triangle.fill") }
            }
        }
    }
    func unpark(_ file: URL) { _ = attempt { try shelf.remove(file) }; model.shelf = shelf.files() }
    func emptyShelf() { _ = attempt { try shelf.empty() }; model.shelf = shelf.files() }

    // MARK: Pointer and keyboard

    /// Rows also slide under a pointer that stands still. Only a real movement selects.
    func point(at index: Int) {
        let pointer = NSEvent.mouseLocation
        guard isShown, pointer != lastPointer else { return }
        lastPointer = pointer
        model.isMouseDriven = true
        select(row: index)
    }

    private func move(_ step: Int) {
        guard !model.clips.isEmpty else { return }
        lastPointer = NSEvent.mouseLocation
        openedByHover = false
        model.isMouseDriven = false
        select(row: max(0, min(model.clips.count - 1, model.selected + step)))
    }

    private func select(row: Int) {
        guard row != model.selected else { return }
        model.selected = row
        if previewModel.isOpen { showPreview() }
    }

    private func handle(_ event: NSEvent) -> Bool {
        if event.type == .pressure {
            // A firm click on a trackpad previews, like in Finder.
            defer { isPressed = event.stage >= 2 }
            if event.stage >= 2, !isPressed, model.isMouseDriven { togglePreview(); return true }
            return false
        }
        guard event.type == .keyDown else { return false }
        let editor = panel.firstResponder as? NSTextView
        // An input method that is composing a character needs every key itself.
        if editor?.hasMarkedText() == true { return false }
        let isSearching = editor != nil, command = !event.modifierFlags.isDisjoint(with: [.command, .control])

        switch Int(event.keyCode) {
        case kVK_Escape:
            if previewModel.isOpen { hidePreview() } else if isSearching || !model.search.isEmpty { clearSearch() } else { close() }
            return true
        case kVK_DownArrow: move(1); return true
        case kVK_UpArrow: move(-1); return true
        case kVK_PageDown: move(7); return true
        case kVK_PageUp: move(-7); return true
        case kVK_Return, kVK_ANSI_KeypadEnter: pick(model.selected); return true
        case kVK_Tab:
            let all = PanelTab.allCases, step = event.modifierFlags.contains(.shift) ? all.count - 1 : 1
            select(all[(model.tab.rawValue + step) % all.count])
            return true
        case kVK_Space where !isSearching: togglePreview(); return true
        default: break
        }
        guard !isSearching, !command, model.tab != .shelf, let typed = event.charactersIgnoringModifiers, let first = typed.unicodeScalars.first else { return false }
        if let n = Int(typed), (1...9).contains(n) { pick(n - 1); return true }
        // Typing anything else starts a search with that character.
        if CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols).contains(first), let searchField {
            panel.makeFirstResponder(searchField)
            searchField.currentEditor()?.selectedRange = NSRange(location: searchField.stringValue.utf16.count, length: 0)
        }
        return false
    }

    // MARK: Preview

    private func togglePreview() { previewModel.isOpen ? hidePreview() : showPreview() }

    func hidePreview() {
        guard previewModel.isOpen else { return }
        withAnimation(Motion.close) { previewModel.isOpen = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.closeTime) { if !self.previewModel.isOpen { self.previewPanel.orderOut(nil) } }
    }

    func showPreview() {
        guard let clip = model.selectedClip, let screen, let content = attempt({ try previewContent(clip) }) else { return hidePreview() }
        var size = CGSize(width: 380, height: min(430, model.size.height))
        if case .image(_, let pixels, _) = content, pixels.width > 0 {
            let scale = min(520 / pixels.width, 420 / pixels.height, 1)
            size = CGSize(width: max(300, pixels.width * scale + 32), height: max(220, pixels.height * scale + 108))
        }
        let margin = PanelRoot.margin, frame = panel.frame
        let body = NSRect(x: frame.midX - model.size.width / 2, y: frame.minY + margin, width: model.size.width, height: model.size.height)
        let place = Placement.preview(size: size, beside: body, visible: screen.visibleFrame)
        openedByHover = false

        let wasOpen = previewModel.isOpen
        withAnimation(wasOpen ? Motion.slide : nil) {
            (previewModel.clip, previewModel.content, previewModel.size, previewModel.isRight) = (clip, content, size, place.isRight)
        }
        previewPanel.setFrame(NSRect(origin: place.origin, size: size).insetBy(dx: -margin, dy: -margin), display: true)
        previewPanel.orderFrontRegardless()
        if !wasOpen { DispatchQueue.main.async { withAnimation(Motion.open) { self.previewModel.isOpen = true } } }
    }

    private func previewContent(_ clip: Clip) throws -> PreviewContent {
        let text = try store.text(of: clip.id)
        switch clip.kind {
        case .image:
            guard let url = store.imageURL(of: clip) else { break }
            let info = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any]
            return .image(url, CGSize(width: info?[kCGImagePropertyPixelWidth] as? Double ?? 0, height: info?[kCGImagePropertyPixelHeight] as? Double ?? 0), clip.size)
        case .file: return .files(text.split(separator: "\n").prefix(200).map { FileFacts(String($0)) })
        case .color: if let value = ColorValue(text) { return .color(value) }
        case .link: if let parts = links.parts(of: text) { return .link(text, parts) }
        case .text, .code: break
        }
        // A huge text would take seconds to lay out. The counts still cover all of it.
        let shown = text.count > 60_000 ? text.prefix(60_000) + "\n…" : text
        return .text(shown, TextCount(text), clip.kind == .code ? [] : TextDetail.find(in: text), isCode: clip.kind == .code)
    }
}

extension NSScreen {
    /// Zero on screens without a notch.
    var notchSize: CGSize {
        guard safeAreaInsets.top > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea else { return .zero }
        return CGSize(width: frame.width - left.width - right.width, height: safeAreaInsets.top)
    }
}
