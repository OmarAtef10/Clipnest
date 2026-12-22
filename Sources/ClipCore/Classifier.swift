import Foundation

public enum Classifier {
    /// The first match wins: colour, link, code, text. Files and images are decided before this, from the clipboard types.
    public static func kind(of text: String, sourceID: String? = nil) -> ClipKind {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if ColorValue(trimmed) != nil { return .color }
        if isLink(trimmed) { return .link }
        if isCodeApp(sourceID) || looksLikeCode(trimmed) { return .code }
        return .text
    }

    public static func isLink(_ s: String) -> Bool {
        guard s.count < 4000, !s.contains(where: \.isWhitespace) else { return false }
        let lower = s.lowercased()
        if lower.hasPrefix("mailto:") { return s.contains("@") }
        if lower.hasPrefix("www.") { return s.dropFirst(4).contains(".") }
        guard ["http://", "https://", "ftp://"].contains(where: lower.hasPrefix) else { return false }
        return URLComponents(string: s)?.host?.isEmpty == false
    }

    static let codeApps: Set<String> = [
        "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium", "com.todesktop.230313mzl4w4u92",
        "dev.zed.Zed", "com.sublimetext.4", "com.sublimetext.3", "com.panic.Nova", "com.apple.Terminal", "com.googlecode.iterm2",
        "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "org.vim.MacVim",
    ]
    static func isCodeApp(_ id: String?) -> Bool {
        guard let id else { return false }
        return codeApps.contains(id) || id.hasPrefix("com.jetbrains.")
    }

    static func looksLikeCode(_ s: String) -> Bool {
        // Long texts are judged by their beginning, so a huge copy stays fast.
        let sample = String(s.prefix(4000))
        if let first = sample.first, first == "{" || first == "[",
           (try? JSONSerialization.jsonObject(with: Data(s.prefix(200_000).utf8))) != nil { return true }
        func has(_ pattern: String) -> Bool { sample.range(of: pattern, options: .regularExpression) != nil }
        var score = 0
        let endings = sample.split(separator: "\n").filter { [";", "{", "}"].contains($0.trimmingCharacters(in: .whitespaces).suffix(1)) }.count
        score += min(endings, 2)
        if has(#"(?m)^\s*(\$ |npm |npx |git |curl |sudo |cd |brew |docker |pip |swift |cargo |ssh )"#) { score += 2 }
        if has(#"</?[a-zA-Z][\w-]*(\s[^<>]*)?/?>"#) { score += 2 }
        if has(#"\b(func|let|var|const|function|def|class|import|return|public|private|struct|enum|SELECT|INSERT|UPDATE)\b"#), has(#"[=(){}\[\];]"#) { score += 1 }
        if has(#"=>|->|==|!=|&&|\|\||::|\w\(.*\)"#) { score += 1 }
        return score >= 2
    }
}

public struct ColorValue: Equatable, Sendable {
    public let red, green, blue, alpha: Double

    /// Accepts #RGB, #RRGGBB, #RRGGBBAA, rgb(), rgba(), hsl() and hsla().
    public init?(_ text: String) {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard s.count < 40 else { return nil }
        if s.hasPrefix("#") {
            var hex = String(s.dropFirst())
            guard hex.allSatisfy(\.isHexDigit), [3, 6, 8].contains(hex.count) else { return nil }
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard let value = UInt64(hex, radix: 16) else { return nil }
            let v = hex.count == 8 ? value : value << 8 | 0xFF
            (red, green, blue, alpha) = (Double(v >> 24 & 0xFF) / 255, Double(v >> 16 & 0xFF) / 255, Double(v >> 8 & 0xFF) / 255, Double(v & 0xFF) / 255)
            return
        }
        guard let open = s.firstIndex(of: "("), s.hasSuffix(")") else { return nil }
        let parts = s[s.index(after: open)...].dropLast().split { ", /".contains($0) }.map(String.init)
        func number(_ p: String, percentOf full: Double = 1) -> Double? {
            p.hasSuffix("%") ? Double(p.dropLast()).map { $0 / 100 * full } : Double(p.replacingOccurrences(of: "deg", with: ""))
        }
        guard parts.count == 3 || parts.count == 4 else { return nil }
        let a = parts.count == 4 ? number(parts[3]) : 1
        guard let a, (0...1).contains(a) else { return nil }
        switch s[..<open] {
        case "rgb", "rgba":
            let c = parts.prefix(3).compactMap { number($0, percentOf: 255) }
            guard c.count == 3, c.allSatisfy({ (0...255).contains($0) }) else { return nil }
            (red, green, blue, alpha) = (c[0] / 255, c[1] / 255, c[2] / 255, a)
        case "hsl", "hsla":
            guard let h = number(parts[0]), parts[1].hasSuffix("%"), parts[2].hasSuffix("%"),
                  let sat = number(parts[1]), let l = number(parts[2]), (0...360).contains(h), (0...1).contains(sat), (0...1).contains(l) else { return nil }
            func channel(_ n: Double) -> Double {
                let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
                return l - sat * min(l, 1 - l) * max(-1, min(k - 3, 9 - k, 1))
            }
            (red, green, blue, alpha) = (channel(0), channel(8), channel(4), a)
        default: return nil
        }
    }

    private func byte(_ v: Double) -> Int { Int((v * 255).rounded()) }
    private var alphaText: String { String(format: "%g", (alpha * 100).rounded() / 100) }

    public var hex: String {
        let base = String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
        return alpha < 1 ? base + String(format: "%02X", byte(alpha)) : base
    }
    public var rgb: String {
        let base = "\(byte(red)), \(byte(green)), \(byte(blue))"
        return alpha < 1 ? "rgba(\(base), \(alphaText))" : "rgb(\(base))"
    }
    public var hsl: String {
        let hi = max(red, green, blue), lo = min(red, green, blue), l = (hi + lo) / 2, d = hi - lo
        var h = 0.0
        let s = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        if d > 0 {
            if hi == red { h = ((green - blue) / d).truncatingRemainder(dividingBy: 6) }
            else if hi == green { h = (blue - red) / d + 2 }
            else { h = (red - green) / d + 4 }
            h = (h * 60 + 360).truncatingRemainder(dividingBy: 360)
        }
        let base = "\(Int(h.rounded())), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%"
        return alpha < 1 ? "hsla(\(base), \(alphaText))" : "hsl(\(base))"
    }
}
