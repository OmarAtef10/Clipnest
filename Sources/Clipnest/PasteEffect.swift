import AppKit
import ApplicationServices
import ClipCore
import SwiftUI

/// The picked clip flies from its row to the text cursor and lands with a ring. Purely decoration: pasting never waits for it.
@Observable final class PasteEffect {
    static let flightTime = 0.3, landingTime = 0.6

    fileprivate(set) var clip: Clip?
    fileprivate var image: URL?
    fileprivate var start = CGPoint.zero
    fileprivate var end = CGPoint.zero
    fileprivate var flight = 0.0
    fileprivate var landing = 0.0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private(set) lazy var window: FloatingPanel = {
        let w = FloatingPanel(content: PasteEffectView(effect: self), takesKeys: false)
        w.level = NSWindow.Level(NSWindow.Level.popUpMenu.rawValue + 1)
        w.ignoresMouseEvents = true
        return w
    }()

    /// Both points are in screen coordinates. `landed` runs when the clip arrives, which is the moment for the sound.
    func play(_ clip: Clip, image: URL?, from: NSPoint, to: NSPoint, landed: @escaping () -> Void) {
        generation += 1
        let mine = generation
        let area = NSRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(from.x - to.x), height: abs(from.y - to.y)).insetBy(dx: -170, dy: -130)
        func inWindow(_ p: NSPoint) -> CGPoint { CGPoint(x: p.x - area.minX, y: area.maxY - p.y) }
        (self.clip, self.image, start, end, flight, landing) = (clip, image, inWindow(from), inWindow(to), 0, 0)
        window.setFrame(area, display: true)
        window.orderFrontRegardless()

        // With Reduce Motion nothing flies. A ring still marks the place.
        let time = Motion.isReduced ? 0.05 : Self.flightTime
        DispatchQueue.main.async { withAnimation(.timingCurve(0.5, 0, 0.75, 0.6, duration: time)) { self.flight = 1 } }
        DispatchQueue.main.asyncAfter(deadline: .now() + time) {
            landed()
            guard mine == self.generation else { return }
            withAnimation(.easeOut(duration: Self.landingTime)) { self.landing = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.landingTime + 0.05) {
                guard mine == self.generation else { return }
                self.window.orderOut(nil)
                self.clip = nil
            }
        }
    }
}

private struct PasteEffectView: View {
    let effect: PasteEffect
    var body: some View {
        ZStack {
            if let clip = effect.clip {
                if !Motion.isReduced {
                    Trail(t: effect.flight, path: path, tint: clip.kind.tint)
                    chip(clip).modifier(Flight(t: effect.flight, path: path))
                }
                Landing(t: effect.landing, center: effect.end, tint: clip.kind.tint, isStill: Motion.isReduced)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).environment(\.colorScheme, .dark)
    }

    private var path: Arc { Arc(from: effect.start, to: effect.end) }

    private func chip(_ clip: Clip) -> some View {
        HStack(spacing: 9) {
            ClipIcon(clip: clip, image: effect.image)
            Text(clip.title).font(.system(size: 13, weight: .medium)).foregroundStyle(.white).lineLimit(1).frame(maxWidth: 170, alignment: .leading)
        }
        .padding(.leading, 9).padding(.trailing, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.base).shadow(color: .black.opacity(0.45), radius: 12, y: 6))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(clip.kind.tint.opacity(0.8), lineWidth: 1.2))
        .fixedSize()
    }
}

/// A gentle curve between two points, bowed to one side so the flight looks thrown rather than dragged.
private struct Arc {
    let from, to: CGPoint
    func point(_ t: Double) -> CGPoint {
        let dx = to.x - from.x, dy = to.y - from.y, bow = min(70, hypot(dx, dy) * 0.22) * (dx < 0 ? -1 : 1), length = max(hypot(dx, dy), 1)
        let middle = CGPoint(x: (from.x + to.x) / 2 + dy / length * bow, y: (from.y + to.y) / 2 - dx / length * bow)
        let a = (1 - t) * (1 - t), b = 2 * t * (1 - t), c = t * t
        return CGPoint(x: a * from.x + b * middle.x + c * to.x, y: a * from.y + b * middle.y + c * to.y)
    }
}

private struct Flight: ViewModifier, Animatable {
    var t: Double
    let path: Arc
    var animatableData: Double { get { t } set { t = newValue } }
    func body(content: Content) -> some View {
        content.scaleEffect(1.04 - 0.8 * t).rotationEffect(.degrees(sin(t * .pi) * (path.to.x < path.from.x ? -7 : 7)))
            .opacity(t < 0.82 ? 1 : max(0, (1 - t) / 0.18)).position(path.point(t))
    }
}

/// Soft dots that follow the clip.
private struct Trail: View, Animatable {
    var t: Double
    let path: Arc, tint: Color
    var animatableData: Double { get { t } set { t = newValue } }
    var body: some View {
        Canvas { context, _ in
            guard t > 0, t < 1 else { return }
            for i in 1...9 {
                let behind = t - 0.12 - Double(i) * 0.05
                guard behind > 0 else { break }
                let p = path.point(behind), r = 9.0 * (1 - Double(i) / 12)
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(tint.opacity(0.75 * (1 - Double(i) / 11))))
            }
        }
    }
}

/// A ring that spreads from the text cursor, with a few sparks.
private struct Landing: View, Animatable {
    var t: Double
    let center: CGPoint, tint: Color, isStill: Bool
    var animatableData: Double { get { t } set { t = newValue } }
    var body: some View {
        Canvas { context, _ in
            guard t > 0, t < 1 else { return }
            func circle(_ c: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
            let fade = 1 - t, radius = isStill ? 20 : 6 + 46 * t
            context.fill(circle(center, radius), with: .radialGradient(Gradient(colors: [tint.opacity(0.55 * fade), .clear]), center: center, startRadius: 0, endRadius: radius))
            context.stroke(circle(center, radius), with: .color(tint.opacity(0.95 * fade)), lineWidth: 0.8 + 4 * fade)
            guard !isStill else { return }
            for i in 0..<10 {
                let angle = Double(i) / 10 * 2 * .pi + 0.3, distance = 12 + 56 * t * (i % 2 == 0 ? 1 : 0.7)
                context.fill(circle(CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance), 3.6 * fade), with: .color((i % 2 == 0 ? tint : .white).opacity(fade)))
            }
        }
    }
}

/// Finds where the text cursor is on screen. It asks for the position only and never reads any text.
enum TextCursor {
    static func find(in process: pid_t) -> NSPoint? {
        let app = AXUIElementCreateApplication(process)
        // An app that is busy must not hold anything up.
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let focused = value(app, kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.25)

        var selection = CFRange()
        if let range = value(element, kAXSelectedTextRangeAttribute), CFGetTypeID(range) == AXValueGetTypeID(), AXValueGetValue(range as! AXValue, .cfRange, &selection) {
            // Standard Mac text fields report an empty range one line too high. The characters around the cursor are exact.
            let at = selection.location
            if let next = bounds(element, at, 1), let point = onScreen(CGPoint(x: next.minX, y: next.midY)) { return point }
            if at > 0, let previous = bounds(element, at - 1, 1), let point = onScreen(CGPoint(x: previous.maxX, y: previous.midY)) { return point }
            if let empty = bounds(element, at, 0), let point = onScreen(CGPoint(x: empty.minX, y: empty.midY)) { return point }
        }
        // Many apps don't tell where the cursor is. The middle of the field is close enough.
        var origin = CGPoint.zero, size = CGSize.zero
        guard let p = value(element, kAXPositionAttribute), let s = value(element, kAXSizeAttribute), CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size), size.width > 0, size.height > 0 else { return nil }
        return onScreen(CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2))
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success ? result : nil
    }
    private static func bounds(_ element: AXUIElement, _ location: Int, _ length: Int) -> CGRect? {
        var range = CFRange(location: location, length: length), result: CFTypeRef?, rect = CGRect.zero
        guard let wanted = AXValueCreate(.cfRange, &range),
              AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, wanted, &result) == .success,
              let result, CFGetTypeID(result) == AXValueGetTypeID(), AXValueGetValue(result as! AXValue, .cgRect, &rect), rect.height > 0 else { return nil }
        return rect
    }
    /// Accessibility counts from the top left of the main screen, windows from the bottom left.
    private static func onScreen(_ p: CGPoint) -> NSPoint? {
        guard let main = NSScreen.screens.first else { return nil }
        let flipped = NSPoint(x: p.x, y: main.frame.maxY - p.y)
        return NSScreen.screens.contains { $0.frame.contains(flipped) } ? flipped : nil
    }
}
