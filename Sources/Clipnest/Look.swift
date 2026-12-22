import ClipCore
import ImageIO
import QuickLookThumbnailing
import SwiftUI

/// Local view state. The `@State` macro only exists inside full Xcode, and this project builds without it.
final class Local<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

enum Ink {
    static let primary = Color.white.opacity(0.94), secondary = Color.white.opacity(0.52), faint = Color.white.opacity(0.3)
    static let surface = Color.white.opacity(0.07), raised = Color.white.opacity(0.13), line = Color.white.opacity(0.09)
    static let accent = Color(nsColor: .controlAccentColor)
    static let base = Color(red: 0.055, green: 0.058, blue: 0.07)
}

enum Motion {
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private static func pick(_ full: Animation) -> Animation { isReduced ? .easeOut(duration: 0.12) : full }
    static var open: Animation { pick(.spring(response: 0.36, dampingFraction: 0.72)) }
    static var topOpen: Animation { pick(.spring(response: 0.42, dampingFraction: 0.76)) }
    static let closeTime = 0.13
    static let close = Animation.easeIn(duration: closeTime)
    static var glide: Animation { pick(.spring(response: 0.24, dampingFraction: 0.8)) }
    static var slide: Animation { pick(.spring(response: 0.34, dampingFraction: 0.8)) }
    static var pop: Animation { pick(.spring(response: 0.3, dampingFraction: 0.55)) }
    static func row(_ index: Int, opening: Bool) -> Animation {
        opening ? pick(.spring(response: 0.42, dampingFraction: 0.76).delay(0.03 + Double(min(index, 11)) * 0.018)) : close
    }
}

extension ClipKind {
    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .file: "doc.fill"
        case .color: "paintpalette.fill"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }
    var tint: Color {
        switch self {
        case .text: Color(red: 0.55, green: 0.6, blue: 0.7)
        case .link: Color(red: 0.3, green: 0.6, blue: 1)
        case .image: Color(red: 0.95, green: 0.42, blue: 0.62)
        case .file: Color(red: 0.98, green: 0.64, blue: 0.28)
        case .color: Color(red: 0.72, green: 0.5, blue: 1)
        case .code: Color(red: 0.25, green: 0.8, blue: 0.62)
        }
    }
    var plural: String { ["text": "Text", "link": "Links", "image": "Images", "file": "Files", "color": "Colors", "code": "Code"][rawValue]! }
}

extension ColorValue { var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) } }

/// The panel in the notch: rounded at the bottom, with small curves at the top that flow into the screen edge.
struct TopShape: Shape {
    var radius: CGFloat, shoulder: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(radius, shoulder) }
        set { radius = newValue.first; shoulder = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        let radius = min(radius, r.height / 2), s = min(shoulder, r.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + s, y: r.minY + s), control: CGPoint(x: r.minX + s, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + s, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: r.minX + s + radius, y: r.maxY), control: CGPoint(x: r.minX + s, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - s - radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - s, y: r.maxY - radius), control: CGPoint(x: r.maxX - s, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - s, y: r.minY + s))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - s, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Blurs whatever is behind the window.
struct Frost: NSViewRepresentable {
    let radius: CGFloat
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        let side = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill(); return true }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        v.maskImage = mask
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// The body of every floating window: solid or glass, a lit edge, and a shadow that stays outside so glass is not darkened by it.
struct Slab: View {
    let settings: Settings
    var radius: CGFloat = 20
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(.black).shadow(color: .black.opacity(0.5), radius: 18, y: 10)
                .overlay(shape.fill(.black).blendMode(.destinationOut)).compositingGroup()
            if settings.glass { Frost(radius: radius) }
            shape.fill(Ink.base.opacity(settings.glass ? 1 - settings.transparency * 0.95 : 1))
            shape.fill(LinearGradient(colors: [.white.opacity(0.07), .clear], startPoint: .top, endPoint: .center))
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.08), .white.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
        }
    }
}

struct KeyCap: View {
    let text: String
    var large = false
    var body: some View {
        Text(text).font(.system(size: large ? 22 : 9.5, weight: .medium, design: .rounded)).foregroundStyle(large ? Ink.primary : Ink.secondary)
            .frame(minWidth: large ? 34 : 9).padding(.horizontal, large ? 10 : 4).padding(.vertical, large ? 11 : 2.5)
            .background(RoundedRectangle(cornerRadius: large ? 11 : 5, style: .continuous).fill(Ink.surface))
            .overlay(RoundedRectangle(cornerRadius: large ? 11 : 5, style: .continuous).strokeBorder(Ink.line))
    }
}

/// Sinks a little when pressed.
struct Squish: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.88 : 1).animation(Motion.pop, value: configuration.isPressed)
    }
}

// MARK: Pictures

enum AppIcons {
    private static var cache: [String: NSImage] = [:]
    static func icon(_ id: String?) -> NSImage? {
        guard let id else { return nil }
        if let hit = cache[id] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[id] = icon
        return icon
    }
    static func name(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

/// A picture of a file, loaded in the background at the size it is shown.
struct Thumbnail: View {
    let url: URL
    let side: CGFloat
    var fills = true
    @StateObject private var image = Local<NSImage?>(nil)
    private static let cache = NSCache<NSString, NSImage>()

    var body: some View {
        Group {
            if let picture = image.value {
                Image(nsImage: picture).resizable().aspectRatio(contentMode: fills ? .fill : .fit).transition(.opacity)
            } else { Color.clear }
        }
        .animation(.easeOut(duration: 0.15), value: image.value == nil)
        .task(id: url) { await load() }
    }

    private func load() async {
        let key = "\(Int(side)) \(url.path)" as NSString
        if let hit = Self.cache.object(forKey: key) { image.value = hit; return }
        let url = url, pixels = side * 2
        let loaded = await Task.detached(priority: .userInitiated) { () -> NSImage? in
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
               let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary) {
                return NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
            }
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: pixels / 2, height: pixels / 2), scale: 2, representationTypes: .all)
            return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }.value
        guard !Task.isCancelled else { return }
        let picture = loaded ?? NSWorkspace.shared.icon(forFile: url.path)
        Self.cache.setObject(picture, forKey: key)
        image.value = picture
    }
}
