import AppKit
import Observation
import SwiftUI

/// Watches the notch, or the top centre of a screen without one: hover or click opens the panel, dragging a file there opens the shelf.
final class TopEdge {
    var onOpen: (_ screen: NSScreen, _ byHover: Bool) -> Void = { _, _ in }
    var onDrag: (_ screen: NSScreen) -> Void = { _ in }
    var onDragEnd: () -> Void = {}
    var onDrop: ([URL]) -> Void = { _ in }

    private var windows: [EdgeWindow] = []
    private var monitor: Any?
    private var screenObserver: Any?
    private var dragTimer: Timer?
    private let dragBoard = NSPasteboard(name: .drag)
    private var lastDrag = 0

    func start() {
        guard monitor == nil else { return }
        lastDrag = dragBoard.changeCount
        makeWindows()
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.makeWindows() }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in self?.noticeDrag() }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        screenObserver.map(NotificationCenter.default.removeObserver)
        (monitor, screenObserver) = (nil, nil)
        dragTimer?.invalidate()
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }

    private func makeWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows = NSScreen.screens.map { EdgeWindow(screen: $0, edge: self) }
    }

    /// A new entry on the drag clipboard with a file in it means someone picked up a file.
    private func noticeDrag() {
        guard dragTimer == nil, dragBoard.changeCount != lastDrag else { return }
        lastDrag = dragBoard.changeCount
        guard dragBoard.types?.contains(.fileURL) == true else { return }
        windows.forEach { $0.setDragging(true) }
        dragTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            self?.dragTimer = nil
            self?.windows.forEach { $0.setDragging(false) }
            self?.onDragEnd()
        }
    }
}

@Observable private final class EdgeModel {
    var isDragging = false
    var isOver = false
    var notch = CGSize.zero
}

private final class EdgeWindow: NSPanel {
    private let target: NSScreen
    private let model = EdgeModel()
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }

    init(screen: NSScreen, edge: TopEdge) {
        target = screen
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(NSWindow.Level.popUpMenu.rawValue - 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        // Said explicitly, a see-through window still notices the pointer.
        ignoresMouseEvents = false
        model.notch = screen.notchSize
        contentView = EdgeView(screen: screen, edge: edge, model: model)
        place(isDragging: false)
        orderFrontRegardless()
    }

    func setDragging(_ on: Bool) {
        if on { place(isDragging: true) }
        withAnimation(on ? Motion.topOpen : Motion.close) { model.isDragging = on }
        if !on { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if !self.model.isDragging { self.place(isDragging: false) } } }
    }

    /// Thin when idle, so the menu bar stays usable. Large while a file is on its way.
    private func place(isDragging: Bool) {
        let notch = target.notchSize
        let size = isDragging ? CGSize(width: max(280, notch.width + 80), height: notch.height + 66)
            : notch.width > 0 ? notch : CGSize(width: 170, height: 3)
        setFrame(NSRect(x: target.frame.midX - size.width / 2, y: target.frame.maxY - size.height, width: size.width, height: size.height), display: true)
    }
}

private final class EdgeView: NSView {
    private let screen: NSScreen
    private weak var edge: TopEdge?
    private let model: EdgeModel
    private var hover: DispatchWorkItem?

    init(screen: NSScreen, edge: TopEdge, model: EdgeModel) {
        (self.screen, self.edge, self.model) = (screen, edge, model)
        super.init(frame: .zero)
        let hint = PassThroughView(rootView: EdgeHint(model: model))
        hint.sizingOptions = []
        hint.autoresizingMask = [.width, .height]
        addSubview(hint)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        registerForDraggedTypes([.fileURL])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A short wait, so moving past the top of the screen does not open anything.
    override func mouseEntered(with event: NSEvent) {
        guard !model.isDragging, NSEvent.pressedMouseButtons == 0 else { return }
        let work = DispatchWorkItem { [weak self] in if let self { self.edge?.onOpen(self.screen, true) } }
        hover = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }
    override func mouseExited(with event: NSEvent) { hover?.cancel() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { hover?.cancel(); edge?.onOpen(screen, false) }

    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
        withAnimation(Motion.pop) { model.isOver = true }
        edge?.onDrag(screen)
        return .copy
    }
    override func draggingExited(_ info: NSDraggingInfo?) { withAnimation(Motion.pop) { model.isOver = false } }
    override func draggingEnded(_ info: NSDraggingInfo) { model.isOver = false }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let files = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        edge?.onDrop(files)
        return !files.isEmpty
    }
}

private final class PassThroughView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Peeks out of the edge while a file is being dragged, to show where it can go.
private struct EdgeHint: View {
    let model: EdgeModel
    var body: some View {
        let on = model.isDragging
        Label("Drag here to park", systemImage: "tray.and.arrow.down.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
            .opacity(on ? 1 : 0).padding(.top, model.notch.height)
            .frame(width: on ? max(220, model.notch.width + 40) : max(120, model.notch.width), height: on ? model.notch.height + 40 : model.notch.height)
            .background(Color.black).clipShape(TopShape(radius: 16, shoulder: 8))
            .scaleEffect(model.isOver ? 1.06 : 1, anchor: .top)
            .opacity(on ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
