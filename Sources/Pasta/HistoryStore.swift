import AppKit
import Combine

/// Persists clipboard history as JSON plus PNG files under ~/Library/Application Support/Pasta.
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []

    let directory: URL
    let imagesDirectory: URL
    private let historyURL: URL
    private var saveWork: DispatchWorkItem?
    var limit: () -> Int = { 500 }

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pasta", isDirectory: true)
        self.directory = base
        self.imagesDirectory = base.appendingPathComponent("images", isDirectory: true)
        self.historyURL = base.appendingPathComponent("history.json")
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        load()
    }

    // MARK: Queries

    func item(id: UUID) -> ClipItem? { items.first { $0.id == id } }

    func imageURL(for item: ClipItem) -> URL? {
        item.imageFile.map { imagesDirectory.appendingPathComponent($0) }
    }

    // MARK: Mutations

    /// If an item with this content already exists, move it to the top and return it.
    func bump(hash: String) -> ClipItem? {
        guard let idx = items.firstIndex(where: { $0.contentHash == hash }) else { return nil }
        var existing = items.remove(at: idx)
        existing.lastUsed = Date()
        items.insert(existing, at: 0)
        scheduleSave()
        return existing
    }

    func add(_ item: ClipItem) {
        items.insert(item, at: 0)
        prune()
        scheduleSave()
    }

    func touch(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: idx)
        item.lastUsed = Date()
        items.insert(item, at: 0)
        scheduleSave()
    }

    func togglePin(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].pinned.toggle()
        scheduleSave()
    }

    func delete(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        removeFiles(of: items.remove(at: idx))
        scheduleSave()
    }

    func clear(keepPinned: Bool = true) {
        let (keep, drop) = items.partitioned { keepPinned && $0.pinned }
        drop.forEach(removeFiles)
        items = keep
        scheduleSave()
    }

    func prune() {
        let max = limit()
        var unpinnedSeen = 0
        var kept: [ClipItem] = []
        for item in items {
            if item.pinned { kept.append(item); continue }
            unpinnedSeen += 1
            if unpinnedSeen <= max { kept.append(item) } else { removeFiles(of: item) }
        }
        if kept.count != items.count { items = kept }
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: historyURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([ClipItem].self, from: data) {
            items = decoded
        } else {
            // Keep a copy of an unreadable file rather than silently overwriting it.
            let backup = historyURL.deletingPathExtension().appendingPathExtension("corrupt.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.copyItem(at: historyURL, to: backup)
        }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: historyURL, options: [.atomic])
    }

    private func removeFiles(of item: ClipItem) {
        if let url = imageURL(for: item) { try? FileManager.default.removeItem(at: url) }
    }
}

extension Array {
    func partitioned(by predicate: (Element) -> Bool) -> ([Element], [Element]) {
        var yes: [Element] = [], no: [Element] = []
        for e in self { if predicate(e) { yes.append(e) } else { no.append(e) } }
        return (yes, no)
    }
}
