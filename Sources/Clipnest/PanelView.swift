import ClipCore
import SwiftUI
import UniformTypeIdentifiers

/// Fills the transparent window. Opening and closing happens in here, so the window itself never has to move.
struct PanelRoot: View {
    static let margin = 46.0
    static let shoulder = 9.0
    let c: PanelController
    private var m: PanelModel { c.model }

    var body: some View {
        ZStack(alignment: .top) {
            // The shadow area belongs to the window, so a click there would otherwise do nothing.
            Color.clear.contentShape(Rectangle()).onTapGesture { c.close() }
            if m.isAtTop { top } else { floating }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onHover { c.pointerChanged(inside: $0) }
    }

    private var floating: some View {
        let hidden = !m.isOpen, still = Motion.isReduced
        return PanelContent(c: c)
            .frame(width: m.size.width, height: m.size.height)
            .blur(radius: hidden && !still ? 6 : 0)
            .background(Slab(settings: c.settings))
            .scaleEffect(hidden && !still ? 0.62 : 1, anchor: UnitPoint(x: m.anchor.x, y: m.anchor.y))
            .opacity(hidden ? 0 : 1)
            .padding(Self.margin)
    }

    /// Black like the notch, and grows from exactly its size. Without a notch it slides out of the screen edge.
    private var top: some View {
        let open = m.isOpen
        let shape = TopShape(radius: open ? 24 : 9, shoulder: open ? Self.shoulder : 5)
        let closed = m.notch.width > 0 ? m.notch : CGSize(width: m.size.width * 0.45, height: 0)
        return PanelContent(c: c)
            .padding(.top, m.notch.height)
            .frame(width: m.size.width, height: m.size.height)
            .opacity(open ? 1 : 0).blur(radius: open || Motion.isReduced ? 0 : 10)
            .scaleEffect(open || Motion.isReduced ? 1 : 0.85, anchor: .top)
            .frame(width: open ? m.size.width + Self.shoulder * 2 : closed.width, height: open ? m.size.height : closed.height, alignment: .top)
            .background(Color.black)
            .clipShape(shape)
            .shadow(color: .black.opacity(open ? 0.5 : 0), radius: 18, y: 8)
            .opacity(open || m.notch.width > 0 ? 1 : 0)
    }
}

struct PanelContent: View {
    let c: PanelController
    private var m: PanelModel { c.model }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                TabBar(c: c)
                Spacer()
                HStack(spacing: 4) { ForEach(m.tab == .shelf ? ["⇥", "esc"] : ["↑↓", "↩", "esc"], id: \.self) { KeyCap(text: $0) } }
            }
            .padding(.horizontal, 14)
            ZStack {
                if m.tab == .shelf {
                    ShelfView(c: c).transition(page)
                } else {
                    VStack(spacing: 10) {
                        SearchBar(c: c)
                        FilterBar(c: c)
                        ClipList(c: c)
                    }
                    .id(m.tab).transition(page)
                }
            }
            .frame(maxHeight: .infinity)
            Footer(c: c)
        }
        .padding(.top, 13).padding(.bottom, 9)
        .foregroundStyle(Ink.primary)
        .font(.system(size: 13))
    }

    private var page: AnyTransition {
        guard !Motion.isReduced else { return .opacity }
        let distance = m.movesForward ? 46.0 : -46.0
        return .asymmetric(insertion: .modifier(active: PageShift(x: distance, visible: false), identity: PageShift(x: 0, visible: true)),
                           removal: .modifier(active: PageShift(x: -distance, visible: false), identity: PageShift(x: 0, visible: true)))
    }
}

private struct PageShift: ViewModifier {
    let x: Double, visible: Bool
    func body(content: Content) -> some View { content.offset(x: x).opacity(visible ? 1 : 0).blur(radius: visible ? 0 : 5) }
}

private struct TabBar: View {
    let c: PanelController
    @Namespace private var pill
    var body: some View {
        HStack(spacing: 2) {
            ForEach(PanelTab.allCases, id: \.self) { tab in
                let isOn = c.model.tab == tab
                Button { c.select(tab) } label: {
                    Text(tab.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(isOn ? Ink.primary : Ink.secondary)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background { if isOn { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Ink.raised).shadow(color: .black.opacity(0.25), radius: 3, y: 1).matchedGeometryEffect(id: "pill", in: pill) } }
                }
                .buttonStyle(Squish()).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Ink.surface))
    }
}

private struct SearchBar: View {
    let c: PanelController
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.secondary)
            SearchField(c: c, text: c.model.search)
            if !c.model.search.isEmpty {
                Button { c.clearSearch() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.secondary) }
                    .buttonStyle(Squish()).transition(.scale.combined(with: .opacity)).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10).frame(height: 31)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(c.model.search.isEmpty ? Ink.line : Ink.accent.opacity(0.7)))
        .animation(Motion.glide, value: c.model.search.isEmpty)
        .padding(.horizontal, 14)
    }
}

/// A real text field, so every language and input method works in the search.
private struct SearchField: NSViewRepresentable {
    let c: PanelController
    let text: String
    func makeCoordinator() -> Coordinator { Coordinator(c: c) }
    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField()
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = .systemFont(ofSize: 13)
        f.textColor = .white
        f.placeholderAttributedString = NSAttributedString(string: "Type to search", attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.35), .font: NSFont.systemFont(ofSize: 13)])
        f.cell?.isScrollable = true
        f.delegate = context.coordinator
        f.setAccessibilityLabel("Search clipboard history")
        c.searchField = f
        return f
    }
    func updateNSView(_ f: NSTextField, context: Context) { if f.stringValue != text { f.stringValue = text } }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let c: PanelController
        init(c: PanelController) { self.c = c }
        func controlTextDidChange(_ note: Notification) { c.search((note.object as? NSTextField)?.stringValue ?? "") }
    }
}

private struct FilterBar: View {
    let c: PanelController
    @Namespace private var pill
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                chip("All", nil)
                ForEach([ClipKind.text, .link, .image, .file, .color, .code], id: \.self) { chip($0.plural, $0) }
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 24)
    }
    private func chip(_ title: String, _ kind: ClipKind?) -> some View {
        let isOn = c.model.filter == kind
        return Button { c.filter(kind) } label: {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(isOn ? .white : Ink.secondary)
                .padding(.horizontal, 8.5).frame(height: 22)
                .background {
                    Capsule().fill(Ink.surface)
                    if isOn { Capsule().fill(Ink.accent.gradient).matchedGeometryEffect(id: "chip", in: pill) }
                }
        }
        .buttonStyle(Squish()).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct ClipList: View {
    private static let top = "top"
    let c: PanelController
    private var m: PanelModel { c.model }
    var body: some View {
        if m.sections.isEmpty { empty } else {
            ScrollViewReader { scroll in
                ScrollView(showsIndicators: false) {
                    Color.clear.frame(height: 0).id(Self.top)
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.accent.opacity(0.24))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Ink.accent.opacity(0.5)))
                            .frame(height: PanelModel.rowHeight - 2).padding(.vertical, 1)
                            .offset(y: m.offset(of: m.selected))
                            .animation(m.isOpen ? Motion.glide : nil, value: m.selected)
                            .opacity(m.isOpen ? 1 : 0)
                        LazyVStack(spacing: 0) {
                            ForEach(m.sections) { section in
                                if let title = section.title {
                                    Text(title.uppercased()).font(.system(size: 9.5, weight: .bold)).kerning(0.8).foregroundStyle(Ink.faint)
                                        .padding(.leading, 9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).frame(height: PanelModel.headerHeight)
                                }
                                ForEach(Array(section.clips.enumerated()), id: \.element.id) { i, clip in
                                    ClipRow(c: c, clip: clip, index: section.start + i, isFrequent: section.title == PanelController.frequentTitle)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 9).padding(.bottom, 4)
                }
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.94), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .onChange(of: m.selected) {
                    guard !m.isMouseDriven, let id = m.selectedClip?.id else { return }
                    withAnimation(Motion.glide) { m.selected == 0 ? scroll.scrollTo(Self.top, anchor: .top) : scroll.scrollTo(id) }
                }
                // A new search or filter always starts at its first match.
                .onChange(of: m.listStart) { scroll.scrollTo(Self.top, anchor: .top) }
            }
        }
    }

    private var empty: some View {
        let isSearching = !m.search.isEmpty || m.filter != nil
        return VStack(spacing: 10) {
            Image(systemName: isSearching ? "magnifyingglass" : m.tab == .pinned ? "star" : "square.on.square.dashed").font(.system(size: 30, weight: .light)).foregroundStyle(Ink.faint)
            Text(isSearching ? "No matches" : m.tab == .pinned ? "Nothing pinned yet" : "Nothing copied yet").font(.system(size: 14, weight: .semibold))
            Text(isSearching ? "Try another word or type." : m.tab == .pinned ? "Point at a clip and click its star to keep it here." : "Copy anything with ⌘C and it shows up here.")
                .font(.system(size: 11.5)).foregroundStyle(Ink.secondary).multilineTextAlignment(.center)
        }
        .padding(30).frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity.combined(with: .scale(scale: 0.95)))
    }
}

struct ClipRow: View {
    let c: PanelController
    let clip: Clip
    let index: Int
    let isFrequent: Bool
    private var m: PanelModel { c.model }

    var body: some View {
        let isPointed = m.isMouseDriven && m.selected == index
        HStack(spacing: 11) {
            ClipIcon(clip: clip, image: c.imageURL(of: clip))
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.title).font(clip.kind == .code || clip.kind == .color ? .system(size: 12, design: .monospaced) : .system(size: 13)).lineLimit(1).truncationMode(clip.kind == .file ? .middle : .tail)
                Text(subtitle).font(.system(size: 10.5)).foregroundStyle(Ink.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                if isPointed {
                    Button { c.delete(clip) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.secondary).frame(width: 24, height: 24) }
                        .buttonStyle(Squish()).transition(.scale(scale: 0.5).combined(with: .opacity)).help("Delete").accessibilityLabel("Delete")
                }
                if isPointed || clip.isPinned {
                    Button { c.togglePin(clip) } label: {
                        Image(systemName: clip.isPinned ? "star.fill" : "star").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(clip.isPinned ? Color.yellow : Ink.secondary).symbolEffect(.bounce, value: clip.isPinned).frame(width: 24, height: 24)
                    }
                    .buttonStyle(Squish()).transition(.scale(scale: 0.5).combined(with: .opacity)).help(clip.isPinned ? "Unpin" : "Pin").accessibilityLabel(clip.isPinned ? "Unpin" : "Pin")
                }
                if index < 9, !isPointed { KeyCap(text: "\(index + 1)").transition(.opacity) }
            }
            .animation(Motion.glide, value: isPointed)
        }
        .padding(.horizontal, 9).frame(height: PanelModel.rowHeight)
        .contentShape(Rectangle())
        .onHover { if $0 { c.point(at: index) } }
        .onTapGesture { c.pick(index) }
        .accessibilityElement(children: .contain).accessibilityLabel("\(clip.title), \(subtitle)").accessibilityAddTraits(.isButton).accessibilityAction { c.pick(index) }
        .opacity(m.isOpen ? 1 : 0).offset(y: m.isOpen || Motion.isReduced ? 0 : 14)
        .animation(Motion.row(index, opening: m.isOpen), value: m.isOpen)
        .transition(Motion.isReduced ? .opacity : .asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity), removal: .opacity))
        .onAppear { c.rowAppeared(index) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { c.rowFrames[index] = $0 }
        .id(clip.id)
    }

    private var subtitle: String {
        let lead = clip.kind == .image ? "\(clip.sourceName) · \(Format.size(clip.size))" : clip.sourceName
        if isFrequent { return "\(lead) · used \(clip.pasteCount)×" }
        return "\(lead) · \(Format.ago(clip.copiedAt, now: m.now))"
    }
}

struct ClipIcon: View {
    let clip: Clip
    let image: URL?
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            Group {
                if let image {
                    Thumbnail(url: image, side: 32).frame(width: 32, height: 32).background(Ink.surface).clipShape(shape).overlay(shape.strokeBorder(Ink.line))
                } else if clip.kind == .color, let value = ColorValue(clip.snippet) {
                    shape.fill(value.color).overlay(shape.strokeBorder(.white.opacity(0.25)))
                } else if clip.kind == .file, let path = clip.paths.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
                } else if let icon = AppIcons.icon(clip.sourceID) {
                    Image(nsImage: icon).resizable()
                } else {
                    shape.fill(clip.kind.tint.opacity(0.22)).overlay(Image(systemName: clip.kind.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(clip.kind.tint))
                }
            }
            .frame(width: 32, height: 32)
            if clip.kind != .color, image != nil || clip.sourceID.flatMap(AppIcons.icon) != nil {
                Image(systemName: clip.kind.symbol).font(.system(size: 7, weight: .black)).foregroundStyle(.white)
                    .frame(width: 15, height: 15).background(Circle().fill(clip.kind.tint)).overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: 1)).offset(x: -4, y: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct Footer: View {
    let c: PanelController
    private var m: PanelModel { c.model }
    var body: some View {
        HStack(spacing: 10) {
            Text(count).contentTransition(.numericText()).animation(Motion.glide, value: count).foregroundStyle(Ink.faint)
            Spacer()
            if let action {
                Button(action.0) { action.1() }.buttonStyle(Squish()).foregroundStyle(m.isConfirmingClear ? Color(red: 1, green: 0.45, blue: 0.42) : Ink.secondary)
                    .contentTransition(.opacity).animation(Motion.glide, value: m.isConfirmingClear)
            }
            Button { c.openSettings() } label: { Image(systemName: "gearshape.fill").font(.system(size: 12)).foregroundStyle(Ink.secondary) }
                .buttonStyle(Squish()).help("Settings").accessibilityLabel("Settings")
        }
        .font(.system(size: 11)).padding(.horizontal, 16).padding(.top, 8)
        .overlay(alignment: .top) { Ink.line.frame(height: 1).padding(.horizontal, 14) }
    }
    private var count: String {
        switch m.tab {
        case .history: m.total == 1 ? "1 item" : "\(m.total.formatted()) items"
        case .pinned: "\(m.sections.first { $0.title == PanelController.pinnedTitle }?.clips.count ?? 0) pinned"
        case .shelf: m.shelf.count == 1 ? "1 file" : "\(m.shelf.count) files"
        }
    }
    private var action: (String, () -> Void)? {
        switch m.tab {
        case .history: m.total == 0 ? nil : (m.isConfirmingClear ? "Click again to clear" : "Clear history", c.clearHistory)
        case .pinned: m.sections.contains { $0.title == PanelController.pinnedTitle } ? ("Unpin all", c.unpinAll) : nil
        case .shelf: m.shelf.isEmpty ? nil : ("Empty shelf", c.emptyShelf)
        }
    }
}

// MARK: Shelf

private struct ShelfView: View {
    let c: PanelController
    private var m: PanelModel { c.model }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack {
            shape.fill(m.isDropTarget ? Ink.accent.opacity(0.14) : Ink.surface.opacity(0.5))
            DropOutline(isActive: m.isDropTarget)
            if m.shelf.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 32, weight: .light)).foregroundStyle(m.isDropTarget ? Ink.accent : Ink.faint)
                        .offset(y: m.isDropTarget ? 5 : 0).scaleEffect(m.isDropTarget ? 1.15 : 1)
                    Text(m.isDropTarget ? "Let go to park it" : "Drop files here").font(.system(size: 14, weight: .semibold))
                    Text("They wait here until you drag them out again.\nThe originals stay where they are.").font(.system(size: 11.5)).foregroundStyle(Ink.secondary).multilineTextAlignment(.center)
                }
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 10) {
                        ForEach(m.shelf, id: \.self) { ShelfItem(c: c, file: $0) }
                    }
                    .padding(12)
                }
                .clipShape(shape)
            }
        }
        .scaleEffect(m.isDropTarget ? 1.012 : 1)
        .animation(Motion.pop, value: m.isDropTarget).animation(Motion.pop, value: m.shelf)
        .padding(.horizontal, 14)
        .onDrop(of: [.fileURL], delegate: ShelfDrop(c: c))
    }
}

private struct ShelfDrop: DropDelegate {
    let c: PanelController
    func dropEntered(info: DropInfo) { c.model.isDropTarget = true }
    func dropExited(info: DropInfo) { c.model.isDropTarget = false }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }
    func performDrop(info: DropInfo) -> Bool {
        c.model.isDropTarget = false
        for provider in info.itemProviders(for: [.fileURL]) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in if let url { DispatchQueue.main.async { c.park([url]) } } }
        }
        return true
    }
}

/// Dashes that start marching while a file hovers over the shelf.
private struct DropOutline: View {
    let isActive: Bool
    var body: some View {
        TimelineView(.animation(paused: !isActive || Motion.isReduced)) { time in
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isActive ? Ink.accent : Ink.raised, style: StrokeStyle(lineWidth: isActive ? 2 : 1.2, lineCap: .round, dash: [6, 6],
                                                                                    dashPhase: isActive ? -time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 12) * 24 : 0))
        }
    }
}

private struct ShelfItem: View {
    let c: PanelController
    let file: URL
    @StateObject private var isPointed = Local(false)
    var body: some View {
        VStack(spacing: 5) {
            Thumbnail(url: file, side: 56, fills: false).frame(width: 56, height: 56).shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            Text(file.lastPathComponent).font(.system(size: 10)).foregroundStyle(Ink.secondary).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center).frame(height: 26, alignment: .top)
        }
        .padding(6).frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isPointed.value ? Ink.surface : .clear))
        .overlay(alignment: .topTrailing) {
            if isPointed.value {
                Button { c.unpark(file) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 14)).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.55)) }
                    .buttonStyle(Squish()).padding(3).transition(.scale.combined(with: .opacity)).accessibilityLabel("Remove from shelf")
            }
        }
        .scaleEffect(isPointed.value ? 1.05 : 1).animation(Motion.pop, value: isPointed.value)
        .contentShape(Rectangle()).onHover { isPointed.value = $0 }
        .onDrag { NSItemProvider(object: file as NSURL) }
        .transition(.scale(scale: 0.4).combined(with: .opacity)).help(file.lastPathComponent)
    }
}
