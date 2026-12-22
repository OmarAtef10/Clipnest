import AppKit
import SwiftUI

/// A window that can take the keyboard while the app you are in stays in front.
final class FloatingPanel: NSPanel {
    var onEvent: ((NSEvent) -> Bool)?
    var takesKeys = true
    override var canBecomeKey: Bool { takesKeys }
    // The system would push the panel down below the menu bar.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
    override func sendEvent(_ event: NSEvent) {
        if onEvent?(event) == true { return }
        super.sendEvent(event)
    }

    init(content: some View, takesKeys: Bool) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.takesKeys = takesKeys
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = FirstClickView(rootView: AnyView(content))
    }
}

/// Lets buttons work on the first click, although the window belongs to an app that is not in front.
private final class FirstClickView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    required init(rootView: AnyView) { super.init(rootView: rootView); sizingOptions = [] }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

/// A short message near the pointer that goes away by itself.
@Observable final class Toast {
    fileprivate var text = ""
    fileprivate var symbol = ""
    fileprivate var isOpen = false
    @ObservationIgnored private lazy var window: FloatingPanel = {
        let w = FloatingPanel(content: ToastView(toast: self), takesKeys: false)
        w.ignoresMouseEvents = true
        return w
    }()
    @ObservationIgnored private var generation = 0

    func show(_ text: String, symbol: String) {
        generation += 1
        let mine = generation
        self.text = text; self.symbol = symbol
        let mouse = NSEvent.mouseLocation, size = CGSize(width: 420, height: 100)
        window.setFrame(NSRect(x: mouse.x - size.width / 2, y: mouse.y - size.height + 10, width: size.width, height: size.height), display: true)
        window.orderFrontRegardless()
        DispatchQueue.main.async { withAnimation(Motion.pop) { self.isOpen = true } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) {
            guard mine == self.generation else { return }
            withAnimation(Motion.close) { self.isOpen = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if mine == self.generation { self.window.orderOut(nil) } }
        }
    }
}

private struct ToastView: View {
    let toast: Toast
    var body: some View {
        Label(toast.text, systemImage: toast.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Capsule().fill(Ink.base).shadow(color: .black.opacity(0.4), radius: 10, y: 4)).overlay(Capsule().strokeBorder(Ink.raised))
            .scaleEffect(toast.isOpen || Motion.isReduced ? 1 : 0.7).opacity(toast.isOpen ? 1 : 0).offset(y: toast.isOpen || Motion.isReduced ? 0 : 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
