// Draws the app icon and makes the two paste sounds. Run from the project folder: swift tools/make-assets.swift
import AppKit

func wav(_ name: String, seconds: Double, _ wave: (Double) -> Double) {
    let rate = 44_100, count = Int(seconds * Double(rate))
    var samples = Data()
    for i in 0..<count {
        let t = Double(i) / Double(rate), attack = min(1, t / 0.0012), end = min(1, Double(count - i) / 300)
        withUnsafeBytes(of: Int16(max(-1, min(1, wave(t) * attack * end)) * 30_000).littleEndian) { samples.append(contentsOf: $0) }
    }
    var file = Data("RIFF".utf8)
    func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { file.append(contentsOf: $0) } }
    func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { file.append(contentsOf: $0) } }
    u32(36 + samples.count); file.append(Data("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
    file.append(Data("data".utf8)); u32(samples.count); file.append(samples)
    try! file.write(to: URL(fileURLWithPath: "Resources/\(name).wav"))
}
func tone(_ t: Double, _ hz: Double, _ decay: Double) -> Double { sin(2 * .pi * hz * t) * exp(-t * decay) }
wav("soft", seconds: 0.16) { t in tone(t, 880 + 500 * exp(-t * 90), 42) * 0.5 + tone(t, 1760, 75) * 0.16 }
wav("wood", seconds: 0.2) { t in tone(t, 410, 38) * 0.55 + tone(t, 1015, 62) * 0.3 + tone(t, 2260, 130) * 0.18 }

func icon(_ side: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: side / 1024, y: side / 1024)
    func shadow(_ y: CGFloat, _ blur: CGFloat, _ a: CGFloat) { c.setShadow(offset: CGSize(width: 0, height: -y * side / 1024), blur: blur * side / 1024, color: NSColor.black.withAlphaComponent(a).cgColor) }
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    c.saveGState(); shadow(12, 28, 0.35); NSColor.black.setFill(); body.fill(); c.restoreGState()
    NSGradient(colors: [NSColor(srgbRed: 0.16, green: 0.17, blue: 0.36, alpha: 1), NSColor(srgbRed: 0.07, green: 0.07, blue: 0.15, alpha: 1)])!.draw(in: body, angle: -90)
    body.addClip()
    let cards: [(CGFloat, CGFloat, NSColor, NSColor)] = [
        (-15, 58, NSColor(srgbRed: 1, green: 0.62, blue: 0.36, alpha: 1), NSColor(srgbRed: 0.96, green: 0.36, blue: 0.5, alpha: 1)),
        (-4, 14, NSColor(srgbRed: 0.72, green: 0.5, blue: 1, alpha: 1), NSColor(srgbRed: 0.42, green: 0.36, blue: 0.98, alpha: 1)),
        (8, -36, NSColor(srgbRed: 0.42, green: 0.9, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.2, green: 0.52, blue: 1, alpha: 1)),
    ]
    for (angle, dy, from, to) in cards {
        c.saveGState()
        c.translateBy(x: 512, y: 512 + dy); c.rotate(by: angle * .pi / 180)
        let card = NSBezierPath(roundedRect: NSRect(x: -205, y: -245, width: 410, height: 490), xRadius: 74, yRadius: 74)
        c.saveGState(); shadow(14, 40, 0.42); to.setFill(); card.fill(); c.restoreGState()
        NSGradient(starting: from, ending: to)!.draw(in: card, angle: -70)
        NSColor.white.withAlphaComponent(0.35).setStroke(); card.lineWidth = 5; card.stroke()
        c.restoreGState()
    }
    c.saveGState()
    c.translateBy(x: 512, y: 476); c.rotate(by: 8 * .pi / 180)
    for (y, w, a) in [(104.0, 236.0, 1.0), (22, 236, 0.72), (-60, 150, 0.72)] { NSColor.white.withAlphaComponent(a).setFill(); NSBezierPath(roundedRect: NSRect(x: -118, y: y, width: w, height: 40), xRadius: 20, yRadius: 20).fill() }
    c.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    try! icon(CGFloat(base * scale)).representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent("icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"))
} }
let pack = Process()
pack.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
pack.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try! pack.run(); pack.waitUntilExit()
print("made", try! FileManager.default.contentsOfDirectory(atPath: "Resources").sorted())
