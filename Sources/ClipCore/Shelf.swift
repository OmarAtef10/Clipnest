import Foundation

/// Parked files. The folder is the shelf: whatever is in it is what the shelf shows. Originals are never touched.
public struct Shelf: Sendable {
    public let folder: URL
    public init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    /// Each file sits in its own numbered folder, so two files with the same name can both be parked.
    public func files() -> [URL] {
        let fm = FileManager.default
        let slots = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap(Int.init).sorted()
        return slots.compactMap { slot in
            try? fm.contentsOfDirectory(at: folder.appendingPathComponent("\(slot)"), includingPropertiesForKeys: nil).first { $0.lastPathComponent != ".DS_Store" }
        }
    }

    public func add(_ file: URL) throws {
        let fm = FileManager.default
        guard !Self.path(file).hasPrefix(Self.path(folder) + "/") else { return }
        let next = (((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap(Int.init).max() ?? 0) + 1
        let slot = folder.appendingPathComponent("\(next)")
        try fm.createDirectory(at: slot, withIntermediateDirectories: false)
        do { try fm.copyItem(at: file, to: slot.appendingPathComponent(file.lastPathComponent)) } catch { try? fm.removeItem(at: slot); throw error }
    }

    public func remove(_ file: URL) throws {
        let slot = file.deletingLastPathComponent()
        guard Self.path(slot.deletingLastPathComponent()) == Self.path(folder) else { return }
        try FileManager.default.removeItem(at: slot)
    }

    /// URLs of one folder can differ in a trailing slash or a /private prefix, so real paths are compared.
    private static func path(_ url: URL) -> String { url.resolvingSymlinksInPath().path }

    public func empty() throws { for file in files() { try remove(file) } }
}
