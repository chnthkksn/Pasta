import Combine
import Foundation
import os

private let storeLog = Logger(subsystem: "io.github.chnthkksn.pasta", category: "store")

/// Clipboard history: in-memory list for the UI, persisted row by row in SQLite
/// (~/Library/Application Support/Pasta/history.sqlite). Images live as PNGs in `images/`.
@MainActor
public final class HistoryStore: ObservableObject {
    @Published public private(set) var items: [ClipItem] = []

    public let directory: URL
    public let imagesDirectory: URL
    private let db: ClipDatabase?
    public var limit: () -> Int = { 500 }

    public init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pasta", isDirectory: true)
        self.directory = base
        self.imagesDirectory = base.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)

        do {
            db = try ClipDatabase(url: base.appendingPathComponent("history.sqlite"))
        } catch {
            storeLog.error("Could not open history database: \(String(describing: error), privacy: .public)")
            db = nil
        }
        migrateLegacyJSON()
        items = db?.loadAll() ?? []
    }

    // MARK: Queries

    public func item(id: UUID) -> ClipItem? { items.first { $0.id == id } }

    public func imageURL(for item: ClipItem) -> URL? {
        item.imageFile.map { imagesDirectory.appendingPathComponent($0) }
    }

    // MARK: Mutations

    /// If an item with this content already exists, move it to the top and return it.
    @discardableResult
    public func bump(hash: String) -> ClipItem? {
        guard let idx = items.firstIndex(where: { $0.contentHash == hash }) else { return nil }
        return moveToTop(at: idx)
    }

    public func add(_ item: ClipItem) {
        items.insert(item, at: 0)
        write { try $0.upsert(item) }
        prune()
    }

    public func touch(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        moveToTop(at: idx)
    }

    public func togglePin(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].pinned.toggle()
        let pinned = items[idx].pinned
        write { try $0.setPinned(id, pinned) }
    }

    public func delete(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: idx)
        removeFiles(of: removed)
        write { try $0.delete([id]) }
    }

    public func clear(keepPinned: Bool = true) {
        let (keep, drop) = items.partitioned { keepPinned && $0.pinned }
        drop.forEach(removeFiles)
        items = keep
        write { try $0.delete(drop.map(\.id)) }
    }

    /// Drops the oldest unpinned items beyond the limit. Pinned items never count toward it.
    public func prune() {
        let max = limit()
        var unpinnedSeen = 0
        var kept: [ClipItem] = []
        var dropped: [ClipItem] = []
        for item in items {
            if item.pinned { kept.append(item); continue }
            unpinnedSeen += 1
            if unpinnedSeen <= max { kept.append(item) } else { dropped.append(item) }
        }
        guard !dropped.isEmpty else { return }
        dropped.forEach(removeFiles)
        items = kept
        write { try $0.delete(dropped.map(\.id)) }
    }

    // MARK: Internals

    @discardableResult
    private func moveToTop(at idx: Int) -> ClipItem {
        var item = items.remove(at: idx)
        item.lastUsed = Date()
        items.insert(item, at: 0)
        let (id, date) = (item.id, item.lastUsed)
        write { try $0.setLastUsed(id, date) }
        return item
    }

    private func write(_ body: (ClipDatabase) throws -> Void) {
        guard let db else { return }
        do { try body(db) } catch {
            storeLog.error("History write failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func removeFiles(of item: ClipItem) {
        if let url = imageURL(for: item) { try? FileManager.default.removeItem(at: url) }
    }

    /// One-time import of the JSON history used by Pasta 0.2.x and earlier.
    private func migrateLegacyJSON() {
        let legacy = directory.appendingPathComponent("history.json")
        guard let db, FileManager.default.fileExists(atPath: legacy.path) else { return }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let old = try decoder.decode([ClipItem].self, from: Data(contentsOf: legacy))
            try db.transaction { for item in old { try db.upsert(item) } }
            let done = directory.appendingPathComponent("history.json.migrated")
            try? FileManager.default.removeItem(at: done)
            try FileManager.default.moveItem(at: legacy, to: done)
            storeLog.info("Migrated \(old.count) items from history.json")
        } catch {
            storeLog.error("Legacy history migration failed: \(String(describing: error), privacy: .public)")
        }
    }
}

extension Array {
    func partitioned(by predicate: (Element) -> Bool) -> ([Element], [Element]) {
        var yes: [Element] = [], no: [Element] = []
        for e in self { if predicate(e) { yes.append(e) } else { no.append(e) } }
        return (yes, no)
    }
}
