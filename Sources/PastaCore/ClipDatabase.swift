import Foundation
import SQLite3

/// Thin SQLite wrapper that persists clips row by row, so a change touches one row
/// instead of rewriting the whole history.
public final class ClipDatabase {
    public enum DBError: Error { case open(String), prepare(String), step(String) }

    private var db: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(url: URL) throws {
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close(db)
            db = nil
            throw DBError.open(message)
        }
        try exec("PRAGMA journal_mode=WAL")
        try exec("PRAGMA synchronous=NORMAL")
        // Clipboards hold sensitive data: overwrite deleted content instead of leaving it in free pages.
        try exec("PRAGMA secure_delete=ON")
        try exec("""
            CREATE TABLE IF NOT EXISTS clips (
                id TEXT PRIMARY KEY,
                kind TEXT NOT NULL,
                text TEXT NOT NULL,
                rtf BLOB,
                image_file TEXT,
                image_width INTEGER,
                image_height INTEGER,
                file_paths TEXT NOT NULL,
                source_bundle_id TEXT,
                source_app_name TEXT,
                created REAL NOT NULL,
                last_used REAL NOT NULL,
                pinned INTEGER NOT NULL,
                content_hash TEXT NOT NULL
            )
            """)
        try exec("CREATE INDEX IF NOT EXISTS clips_last_used ON clips(last_used DESC)")
    }

    deinit { sqlite3_close(db) }

    // MARK: Queries

    public func loadAll() throws -> [ClipItem] {
        var items: [ClipItem] = []
        try query("""
            SELECT id, kind, text, rtf, image_file, image_width, image_height, file_paths,
                   source_bundle_id, source_app_name, created, last_used, pinned, content_hash
            FROM clips ORDER BY last_used DESC
            """) { stmt in
            guard let id = UUID(uuidString: Self.string(stmt, 0) ?? ""),
                  let kind = ClipKind(rawValue: Self.string(stmt, 1) ?? "") else { return }
            let paths = (Self.string(stmt, 7)?.data(using: .utf8))
                .flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
            items.append(ClipItem(
                id: id, kind: kind, text: Self.string(stmt, 2) ?? "", rtf: Self.data(stmt, 3),
                imageFile: Self.string(stmt, 4), imageWidth: Self.int(stmt, 5), imageHeight: Self.int(stmt, 6),
                filePaths: paths, sourceBundleID: Self.string(stmt, 8), sourceAppName: Self.string(stmt, 9),
                created: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 10)),
                lastUsed: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 11)),
                pinned: sqlite3_column_int(stmt, 12) != 0,
                contentHash: Self.string(stmt, 13) ?? ""))
        }
        return items
    }

    public var count: Int {
        var n = 0
        try? query("SELECT COUNT(*) FROM clips") { n = Int(sqlite3_column_int64($0, 0)) }
        return n
    }

    // MARK: Writes

    public func upsert(_ item: ClipItem) throws {
        let paths = (try? JSONEncoder().encode(item.filePaths)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        try run("""
            INSERT OR REPLACE INTO clips (id, kind, text, rtf, image_file, image_width, image_height, file_paths,
                                          source_bundle_id, source_app_name, created, last_used, pinned, content_hash)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, [item.id.uuidString, item.kind.rawValue, item.text, item.rtf, item.imageFile, item.imageWidth,
                  item.imageHeight, paths, item.sourceBundleID, item.sourceAppName,
                  item.created.timeIntervalSince1970, item.lastUsed.timeIntervalSince1970,
                  item.pinned ? 1 : 0, item.contentHash])
    }

    public func setLastUsed(_ id: UUID, _ date: Date) throws {
        try run("UPDATE clips SET last_used = ? WHERE id = ?", [date.timeIntervalSince1970, id.uuidString])
    }

    public func setPinned(_ id: UUID, _ pinned: Bool) throws {
        try run("UPDATE clips SET pinned = ? WHERE id = ?", [pinned ? 1 : 0, id.uuidString])
    }

    public func delete(_ ids: [UUID]) throws {
        guard !ids.isEmpty else { return }
        try transaction {
            for id in ids { try run("DELETE FROM clips WHERE id = ?", [id.uuidString]) }
        }
        // Flush and truncate the write-ahead log so deleted content doesn't linger in it.
        try exec("PRAGMA wal_checkpoint(TRUNCATE)")
    }

    public func transaction(_ body: () throws -> Void) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            try body()
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    // MARK: Plumbing

    private func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else {
            let message = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw DBError.step(message)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DBError.prepare(String(cString: sqlite3_errmsg(db)))
        }
        return stmt
    }

    private func run(_ sql: String, _ params: [Any?]) throws {
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        for (i, value) in params.enumerated() {
            let idx = Int32(i + 1)
            switch value {
            case nil: sqlite3_bind_null(stmt, idx)
            case let v as String: sqlite3_bind_text(stmt, idx, v, -1, Self.transient)
            case let v as Data:
                _ = v.withUnsafeBytes { sqlite3_bind_blob(stmt, idx, $0.baseAddress, Int32(v.count), Self.transient) }
            case let v as Int: sqlite3_bind_int64(stmt, idx, Int64(v))
            case let v as Double: sqlite3_bind_double(stmt, idx, v)
            default: sqlite3_bind_null(stmt, idx)
            }
        }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw DBError.step(String(cString: sqlite3_errmsg(db))) }
    }

    private func query(_ sql: String, row: (OpaquePointer?) -> Void) throws {
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW { row(stmt); rc = sqlite3_step(stmt) }
        guard rc == SQLITE_DONE else { throw DBError.step(String(cString: sqlite3_errmsg(db))) }
    }

    private static func string(_ stmt: OpaquePointer?, _ col: Int32) -> String? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL, let c = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: c)
    }

    private static func data(_ stmt: OpaquePointer?, _ col: Int32) -> Data? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL, let p = sqlite3_column_blob(stmt, col) else { return nil }
        return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, col)))
    }

    private static func int(_ stmt: OpaquePointer?, _ col: Int32) -> Int? {
        sqlite3_column_type(stmt, col) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, col))
    }
}
