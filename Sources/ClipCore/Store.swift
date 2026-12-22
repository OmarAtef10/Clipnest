import Foundation
import SQLite3

public struct StoreError: LocalizedError {
    public let errorDescription: String?
}

/// The saved history: one SQLite file, plus a folder with the images. Every call is safe from any thread.
public final class Store: @unchecked Sendable {
    public let folder: URL
    private let images: URL
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "store")
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(folder: URL) throws {
        self.folder = folder
        images = folder.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        guard sqlite3_open(folder.appendingPathComponent("history.sqlite").path, &db) == SQLITE_OK else { throw lastError() }
        sqlite3_busy_timeout(db, 2000)
        // secure_delete overwrites deleted clips instead of leaving them readable in the file.
        for pragma in ["journal_mode=WAL", "synchronous=NORMAL", "foreign_keys=ON", "secure_delete=ON"] { try run("PRAGMA \(pragma)") }
        try migrate()
        try removeOrphanImages()
    }

    deinit { sqlite3_close(db) }

    private func migrate() throws {
        let version = try rows("PRAGMA user_version") { sqlite3_column_int($0, 0) }.first ?? 0
        if version > 1 { throw StoreError(errorDescription: "This history was saved by a newer version of the app.") }
        guard version < 1 else { return }
        try transaction {
            try run("""
                CREATE TABLE clips (
                    id INTEGER PRIMARY KEY, kind TEXT NOT NULL, text TEXT NOT NULL, hash TEXT NOT NULL UNIQUE,
                    source_id TEXT, source_name TEXT NOT NULL, first_copied REAL NOT NULL, last_copied REAL NOT NULL,
                    paste_count INTEGER NOT NULL DEFAULT 0, pinned_at REAL, size INTEGER NOT NULL, item_count INTEGER NOT NULL, image_file TEXT)
                """)
            try run("CREATE INDEX clips_recent ON clips(last_copied DESC)")
            try run("""
                CREATE TABLE clip_formats (
                    clip_id INTEGER NOT NULL REFERENCES clips(id) ON DELETE CASCADE,
                    item INTEGER NOT NULL, type TEXT NOT NULL, data BLOB, file TEXT)
                """)
            try run("CREATE INDEX clip_formats_clip ON clip_formats(clip_id)")
            try run("PRAGMA user_version = 1")
        }
    }

    // MARK: Writing

    /// Saves a new clip. If the same content is already there, that clip moves to the top and keeps its pin and count.
    @discardableResult public func save(_ d: Draft) throws -> Int64 {
        try queue.sync {
            let imageFile = d.kind == .image ? "\(d.hash).\(Self.fileExtension(d.formats[0].type))" : nil
            if let imageFile { try d.formats[0].data.write(to: images.appendingPathComponent(imageFile), options: .atomic) }
            return try transaction {
                try run("""
                    INSERT INTO clips (kind, text, hash, source_id, source_name, first_copied, last_copied, size, item_count, image_file)
                    VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?6, ?7, ?8, ?9)
                    ON CONFLICT(hash) DO UPDATE SET kind = ?1, source_id = ?4, source_name = ?5, last_copied = ?6, size = ?7
                    """, d.kind.rawValue, d.text, d.hash, d.sourceID, d.sourceName, d.date.timeIntervalSince1970, d.size, d.itemCount, imageFile)
                let id = try rows("SELECT id FROM clips WHERE hash = ?", d.hash) { sqlite3_column_int64($0, 0) }[0]
                try run("DELETE FROM clip_formats WHERE clip_id = ?", id)
                for f in d.formats {
                    try run("INSERT INTO clip_formats (clip_id, item, type, data, file) VALUES (?, ?, ?, ?, ?)",
                            id, f.item, f.type, imageFile == nil ? f.data : nil, imageFile)
                }
                return id
            }
        }
    }

    public func setPinned(_ id: Int64, _ pinned: Bool) throws {
        try queue.sync { try run("UPDATE clips SET pinned_at = ? WHERE id = ?", pinned ? Date().timeIntervalSince1970 : nil, id) }
    }
    public func unpinAll() throws { try queue.sync { try run("UPDATE clips SET pinned_at = NULL") } }
    public func countPaste(_ id: Int64) throws { try queue.sync { try run("UPDATE clips SET paste_count = paste_count + 1 WHERE id = ?", id) } }

    public func delete(_ id: Int64) throws { try remove("id = ?", id) }
    /// Everything except pinned clips.
    public func clear() throws { try remove("pinned_at IS NULL") }
    /// Old clips, never pinned ones.
    public func expire(before date: Date) throws { try remove("pinned_at IS NULL AND last_copied < ?", date.timeIntervalSince1970) }

    private func remove(_ condition: String, _ values: Any?...) throws {
        try queue.sync {
            let files = try rows("SELECT image_file FROM clips WHERE image_file IS NOT NULL AND \(condition)", list: values) { Self.string($0, 0) }
            try run("DELETE FROM clips WHERE \(condition)", list: values)
            guard sqlite3_changes(db) > 0 else { return }
            for file in files { try? FileManager.default.removeItem(at: images.appendingPathComponent(file)) }
            // Empties the write-ahead file too, so deleted text is not left behind there.
            _ = try rows("PRAGMA wal_checkpoint(TRUNCATE)") { _ in }
        }
    }

    // MARK: Reading

    private static let columns = "id, kind, substr(text, 1, 600), source_id, source_name, last_copied, paste_count, pinned_at IS NOT NULL, size, item_count, image_file"
    public static let frequentPastes = 3

    public func recent(kind: ClipKind? = nil, search: String = "", limit: Int = 200) throws -> [Clip] {
        try find("pinned_at IS NULL", kind, search, "last_copied DESC, id DESC", limit)
    }
    public func pinned(kind: ClipKind? = nil, search: String = "") throws -> [Clip] {
        try find("pinned_at IS NOT NULL", kind, search, "pinned_at DESC, id DESC", 1000)
    }
    public func frequent(search: String = "") throws -> [Clip] {
        try find("pinned_at IS NULL AND paste_count >= \(Self.frequentPastes)", nil, search, "paste_count DESC, last_copied DESC", 12)
    }
    public func count() throws -> Int { try queue.sync { try rows("SELECT count(*) FROM clips") { Int(sqlite3_column_int64($0, 0)) }[0] } }

    private func find(_ base: String, _ kind: ClipKind?, _ search: String, _ order: String, _ limit: Int) throws -> [Clip] {
        var condition = base, values: [Any?] = []
        if let kind { condition += " AND kind = ?"; values.append(kind.rawValue) }
        let words = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty {
            let escaped = words.replacingOccurrences(of: #"([\\%_])"#, with: #"\\$1"#, options: .regularExpression)
            condition += #" AND (text LIKE ? ESCAPE '\' OR source_name LIKE ? ESCAPE '\')"#
            values += ["%\(escaped)%", "%\(escaped)%"]
        }
        return try queue.sync {
            try rows("SELECT \(Self.columns) FROM clips WHERE \(condition) ORDER BY \(order) LIMIT \(limit)", list: values) { s in
                Clip(id: sqlite3_column_int64(s, 0), kind: ClipKind(rawValue: Self.string(s, 1)) ?? .text, snippet: Self.string(s, 2),
                     sourceID: Self.optional(s, 3), sourceName: Self.string(s, 4), copiedAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 5)),
                     pasteCount: Int(sqlite3_column_int64(s, 6)), isPinned: sqlite3_column_int(s, 7) != 0, size: Int(sqlite3_column_int64(s, 8)),
                     itemCount: Int(sqlite3_column_int64(s, 9)), imageFile: Self.optional(s, 10))
            }
        }
    }

    public func text(of id: Int64) throws -> String {
        try queue.sync { try rows("SELECT text FROM clips WHERE id = ?", id) { Self.string($0, 0) }.first ?? "" }
    }

    public func formats(of id: Int64) throws -> [ClipFormat] {
        try queue.sync {
            try rows("SELECT item, type, data, file FROM clip_formats WHERE clip_id = ? ORDER BY rowid", id) { s -> ClipFormat? in
                let data: Data
                if let file = Self.optional(s, 3) {
                    guard let saved = try? Data(contentsOf: images.appendingPathComponent(file)) else { return nil }
                    data = saved
                } else {
                    data = sqlite3_column_blob(s, 2).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(s, 2))) } ?? Data()
                }
                return ClipFormat(item: Int(sqlite3_column_int64(s, 0)), type: Self.string(s, 1), data: data)
            }.compactMap { $0 }
        }
    }

    public func imageURL(of clip: Clip) -> URL? { clip.imageFile.map { images.appendingPathComponent($0) } }

    /// Images left behind if the app stopped between writing a file and saving its row.
    private func removeOrphanImages() throws {
        let known = Set(try rows("SELECT image_file FROM clips WHERE image_file IS NOT NULL") { Self.string($0, 0) })
        for file in try FileManager.default.contentsOfDirectory(atPath: images.path) where !known.contains(file) {
            try? FileManager.default.removeItem(at: images.appendingPathComponent(file))
        }
    }

    private static func fileExtension(_ type: String) -> String {
        ["public.png": "png", "public.jpeg": "jpg", "public.heic": "heic", "com.compuserve.gif": "gif", "public.tiff": "tiff"][type] ?? "img"
    }

    // MARK: SQLite

    private func lastError() -> StoreError { StoreError(errorDescription: "The clipboard history could not be used: \(String(cString: sqlite3_errmsg(db)))") }
    private static func string(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
    private static func optional(_ s: OpaquePointer, _ i: Int32) -> String? { sqlite3_column_text(s, i).map { String(cString: $0) } }

    private func transaction<T>(_ body: () throws -> T) throws -> T {
        try run("BEGIN IMMEDIATE")
        do { let value = try body(); try run("COMMIT"); return value } catch { try? run("ROLLBACK"); throw error }
    }
    private func run(_ sql: String, _ values: Any?...) throws { try run(sql, list: values) }
    private func run(_ sql: String, list: [Any?]) throws { _ = try rows(sql, list: list) { _ in } }
    private func rows<T>(_ sql: String, _ values: Any?..., read: (OpaquePointer) -> T) throws -> [T] { try rows(sql, list: values, read: read) }
    private func rows<T>(_ sql: String, list: [Any?], read: (OpaquePointer) -> T) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw lastError() }
        defer { sqlite3_finalize(statement) }
        for (i, value) in list.enumerated() {
            let n = Int32(i + 1)
            switch value {
            case let v as String: sqlite3_bind_text(statement, n, v, -1, Self.transient)
            case let v as Int: sqlite3_bind_int64(statement, n, Int64(v))
            case let v as Int64: sqlite3_bind_int64(statement, n, v)
            case let v as Double: sqlite3_bind_double(statement, n, v)
            case let v as Data: _ = v.withUnsafeBytes { sqlite3_bind_blob64(statement, n, $0.baseAddress, sqlite3_uint64(v.count), Self.transient) }
            case nil: sqlite3_bind_null(statement, n)
            default: preconditionFailure("Unsupported value")
            }
        }
        var result: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: result.append(read(statement))
            case SQLITE_DONE: return result
            default: throw lastError()
            }
        }
    }
}
