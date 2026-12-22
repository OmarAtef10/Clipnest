import Foundation

public enum ClipKind: String, CaseIterable, Sendable {
    case text, link, image, file, color, code
}

/// One row of the history, light enough to keep hundreds in memory. The full content stays in the store.
public struct Clip: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let kind: ClipKind
    /// The first few hundred characters. For files, their paths, one per line.
    public let snippet: String
    public let sourceID: String?
    public let sourceName: String
    public let copiedAt: Date
    public let pasteCount: Int
    public let isPinned: Bool
    public let size: Int
    public let itemCount: Int
    public let imageFile: String?

    public var paths: [String] { kind == .file ? snippet.split(separator: "\n").map(String.init) : [] }

    public var title: String {
        switch kind {
        case .file:
            let first = paths.first.map { ($0 as NSString).lastPathComponent } ?? "File"
            return itemCount > 1 ? "\(first) and \(itemCount - 1) more" : first
        case .image:
            return "Image"
        default:
            return snippet.split(whereSeparator: \.isNewline).lazy
                .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? "Empty text"
        }
    }
}

/// One format of one copied item, exactly as the other app put it on the clipboard.
public struct ClipFormat: Equatable, Sendable {
    public let item: Int
    public let type: String
    public let data: Data
    public init(item: Int, type: String, data: Data) { self.item = item; self.type = type; self.data = data }
}

/// A clip that has been read and classified but not saved yet.
public struct Draft: Sendable {
    public var kind: ClipKind
    public var text: String
    public var hash: String
    public var sourceID: String?
    public var sourceName: String
    public var date: Date
    public var itemCount: Int
    public var formats: [ClipFormat]
    public var size: Int { formats.reduce(0) { $0 + $1.data.count } }
}
