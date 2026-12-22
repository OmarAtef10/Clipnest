import ClipCore
import SwiftUI

struct FileFacts: Identifiable {
    let url: URL
    let exists: Bool, isFolder: Bool
    let detail: String
    var id: URL { url }
    var isImage: Bool { UTTypeCheck.isImage(url) }

    init(_ path: String) {
        url = URL(fileURLWithPath: path)
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey, .contentModificationDateKey])
        exists = values != nil
        isFolder = values?.isDirectory == true
        var parts: [String] = []
        if isFolder {
            let n = (try? FileManager.default.contentsOfDirectory(atPath: path).filter { !$0.hasPrefix(".") }.count) ?? 0
            parts.append(n == 1 ? "1 item" : "\(n) items")
        } else if let size = values?.fileSize { parts.append(Format.size(size)) }
        if let date = values?.contentModificationDate { parts.append(date.formatted(date: .abbreviated, time: .shortened)) }
        detail = exists ? parts.joined(separator: " · ") : "Moved or deleted since you copied it"
    }
}

enum UTTypeCheck {
    static func isImage(_ url: URL) -> Bool { ["png", "jpg", "jpeg", "heic", "gif", "tiff", "tif", "webp", "bmp"].contains(url.pathExtension.lowercased()) }
}

enum PreviewContent {
    case text(String, TextCount, [TextDetail], isCode: Bool)
    case image(URL, CGSize, Int)
    case files([FileFacts])
    case color(ColorValue)
    case link(String, LinkCleaner.Parts)
}

@Observable final class PreviewModel {
    var isOpen = false
    var isRight = true
    var size = CGSize(width: 380, height: 420)
    var clip: Clip?
    var content: PreviewContent?
}

struct PreviewRoot: View {
    let model: PreviewModel
    let settings: Settings
    let copy: (String) -> Void
    var body: some View {
        ZStack {
            if let content = model.content, let clip = model.clip {
                PreviewBody(clip: clip, content: content, copy: copy).id(clip.id).transition(.opacity)
            }
        }
        .frame(width: model.size.width, height: model.size.height)
        .blur(radius: model.isOpen || Motion.isReduced ? 0 : 5)
        .background(Slab(settings: settings))
        .scaleEffect(model.isOpen || Motion.isReduced ? 1 : 0.86, anchor: UnitPoint(x: model.isRight ? 0 : 1, y: 0.3))
        .opacity(model.isOpen ? 1 : 0)
        .padding(PanelRoot.margin)
        .environment(\.colorScheme, .dark).foregroundStyle(Ink.primary).font(.system(size: 13))
    }
}

private struct PreviewBody: View {
    let clip: Clip
    let content: PreviewContent
    let copy: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: clip.kind.symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 26, height: 26).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(clip.kind.tint.gradient))
                VStack(alignment: .leading, spacing: 1) {
                    Text(heading).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text("\(clip.sourceName) · \(clip.copiedAt.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 10.5)).foregroundStyle(Ink.secondary)
                }
                Spacer()
                KeyCap(text: "space")
            }
            VStack(alignment: .leading, spacing: 12) { main }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(16)
    }

    private var heading: String {
        switch content {
        case .text: clip.kind == .code ? "Code" : "Text"
        case .image: "Image"
        case .files(let f): f.count == 1 ? f[0].url.lastPathComponent : "\(f.count) files"
        case .color(let v): v.hex
        case .link(_, let p): p.host
        }
    }

    @ViewBuilder private var main: some View {
        switch content {
        case .text(let text, let count, let details, let isCode):
            ScrollView { Text(text).font(isCode ? .system(size: 11.5, design: .monospaced) : .system(size: 13)).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12) }
                .background(well)
            if !details.isEmpty {
                VStack(spacing: 0) { ForEach(details) { CopyRow(symbol: symbol($0.kind), label: $0.value, value: $0.value, copy: copy) } }.background(well)
            }
            facts([(count.words, "word"), (count.characters, "character"), (count.lines, "line")].map { "\($0.formatted()) \($1)\($0 == 1 ? "" : "s")" }.joined(separator: " · "))
        case .image(let url, let size, let bytes):
            Thumbnail(url: url, side: 700, fills: false).frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            facts("\(Int(size.width)) × \(Int(size.height)) · \(Format.size(bytes))")
        case .files(let files):
            if files.count == 1, let file = files.first {
                VStack(spacing: 14) {
                    if file.exists { Thumbnail(url: file.url, side: 280, fills: false).frame(maxWidth: .infinity, maxHeight: .infinity).shadow(color: .black.opacity(0.35), radius: 10, y: 5) }
                    else { Image(systemName: "questionmark.folder").font(.system(size: 42, weight: .light)).foregroundStyle(Ink.faint).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    facts(file.detail)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 12) {
                        ForEach(files) { file in
                            VStack(spacing: 5) {
                                Thumbnail(url: file.url, side: 88, fills: file.isImage).frame(width: 96, height: 76).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                Text(file.url.lastPathComponent).font(.system(size: 10)).foregroundStyle(Ink.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            .help(file.detail)
                        }
                    }
                }
            }
        case .color(let value):
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(value.color).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.2))).frame(maxHeight: .infinity)
            VStack(spacing: 0) {
                CopyRow(symbol: "number", label: value.hex, value: value.hex, copy: copy)
                CopyRow(symbol: "circle.grid.3x3.fill", label: value.rgb, value: value.rgb, copy: copy)
                CopyRow(symbol: "dial.low", label: value.hsl, value: value.hsl, copy: copy)
            }
            .background(well)
        case .link(let link, let parts):
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(parts.host).font(.system(size: 19, weight: .bold)).textSelection(.enabled)
                    if !parts.path.isEmpty, parts.path != "/" { Text(parts.path.removingPercentEncoding ?? parts.path).foregroundStyle(Ink.secondary).textSelection(.enabled) }
                    ForEach(parts.parameters) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(p.name).font(.system(size: 11, weight: .semibold, design: .monospaced)).strikethrough(p.isTracker)
                            Text(p.value).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.secondary).lineLimit(2).strikethrough(p.isTracker)
                            Spacer(minLength: 0)
                            if p.isTracker { Text("Tracker").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color(red: 1, green: 0.62, blue: 0.35)).padding(.horizontal, 7).padding(.vertical, 2.5).background(Capsule().fill(Color.orange.opacity(0.18))) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            .background(well)
            VStack(spacing: 0) {
                CopyRow(symbol: "link", label: "Copy link", value: link, copy: copy)
                if parts.hasTrackers { CopyRow(symbol: "eye.slash", label: "Copy without tracking", value: parts.clean, copy: copy) }
            }
            .background(well)
        }
    }

    private var well: some View { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.surface) }
    private func facts(_ text: String) -> some View { Text(text).font(.system(size: 11)).foregroundStyle(Ink.secondary).frame(maxWidth: .infinity, alignment: .center) }
    private func symbol(_ kind: TextDetail.Kind) -> String {
        switch kind { case .email: "envelope.fill"; case .phone: "phone.fill"; case .date: "calendar"; case .link: "link"; case .address: "mappin.and.ellipse" }
    }
}

/// One line that copies its value. The icon turns into a tick as confirmation.
private struct CopyRow: View {
    let symbol, label, value: String
    let copy: (String) -> Void
    @StateObject private var isPointed = Local(false)
    @StateObject private var isDone = Local(false)
    var body: some View {
        Button {
            copy(value)
            isDone.value = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { isDone.value = false }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: isDone.value ? "checkmark.circle.fill" : symbol).contentTransition(.symbolEffect(.replace)).foregroundStyle(isDone.value ? .green : Ink.secondary).frame(width: 18)
                Text(isDone.value ? "Copied" : label).lineLimit(1).truncationMode(.middle).contentTransition(.opacity)
                Spacer()
                if isPointed.value, !isDone.value { Text("Copy").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.secondary).transition(.opacity) }
            }
            .font(.system(size: 12)).padding(.horizontal, 11).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isPointed.value ? Ink.surface : .clear).padding(3))
        }
        .buttonStyle(Squish()).onHover { isPointed.value = $0 }
        .animation(Motion.glide, value: isPointed.value).animation(Motion.pop, value: isDone.value)
    }
}
