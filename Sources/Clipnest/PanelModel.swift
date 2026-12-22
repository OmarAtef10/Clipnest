import AppKit
import ClipCore
import Observation

enum PanelTab: Int, CaseIterable {
    case history, pinned, shelf
    var title: String { ["History", "Pinned", "Shelf"][rawValue] }
}

struct ClipSection: Identifiable {
    let title: String?
    let clips: [Clip]
    /// Position of the first clip in the whole list.
    let start: Int
    var id: String { title ?? "" }
}

/// Everything the panel shows. The views read it, the controller changes it.
@Observable final class PanelModel {
    // How it appears
    var isOpen = false
    var isAtTop = false
    var anchor = CGPoint(x: 0, y: 0)
    var size = CGSize(width: 390, height: 480)
    var notch = CGSize.zero

    // What it shows
    var tab = PanelTab.history
    var movesForward = true
    var search = ""
    var filter: ClipKind?
    var sections: [ClipSection] = []
    var selected = 0
    var isMouseDriven = false
    var total = 0
    var isConfirmingClear = false
    var now = Date()
    var shelf: [URL] = []
    var isDropTarget = false
    /// Goes up whenever the list should jump back to its start.
    var listStart = 0

    static let rowHeight = 48.0, headerHeight = 26.0

    var clips: [Clip] { sections.flatMap(\.clips) }
    var selectedClip: Clip? { clips.indices.contains(selected) ? clips[selected] : nil }

    /// Distance from the top of the list to a row. Rows have a fixed height, so the highlight can glide to any of them.
    func offset(of index: Int) -> Double {
        var y = 0.0
        for s in sections {
            if s.title != nil { y += Self.headerHeight }
            if index < s.start + s.clips.count { return y + Double(index - s.start) * Self.rowHeight }
            y += Double(s.clips.count) * Self.rowHeight
        }
        return y
    }

    func show(_ groups: [(String?, [Clip])]) {
        var start = 0
        sections = groups.filter { !$0.1.isEmpty }.map { title, clips in
            defer { start += clips.count }
            return ClipSection(title: title, clips: clips, start: start)
        }
    }
}

enum Format {
    static func ago(_ date: Date, now: Date) -> String {
        let s = now.timeIntervalSince(date)
        switch s {
        case ..<45: return "just now"
        case ..<3570: return "\(max(1, Int((s / 60).rounded()))) min ago"
        case ..<86_400: return "\(Int((s / 3600).rounded())) hr ago"
        case ..<172_800: return "yesterday"
        case ..<604_800: return "\(Int(s / 86_400)) days ago"
        default: return date.formatted(date: .abbreviated, time: .omitted)
        }
    }
    static func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}
