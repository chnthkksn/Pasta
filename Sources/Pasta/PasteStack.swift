import Foundation

/// Sequential paste queue: collect several clips, then paste them back one after another in order.
/// The queue and the collecting state are saved, so they survive quitting Pasta.
@MainActor
final class PasteStack: ObservableObject {
    @Published var isCollecting: Bool { didSet { save() } }
    @Published private(set) var queue: [UUID] { didSet { save() } }

    private let defaults: UserDefaults
    private enum Keys {
        static let queue = "pasteQueue"
        static let collecting = "pasteQueueCollecting"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        queue = (defaults.stringArray(forKey: Keys.queue) ?? []).compactMap(UUID.init(uuidString:))
        isCollecting = defaults.bool(forKey: Keys.collecting)
    }

    /// Starts or stops collecting new copies. Items already queued are kept.
    func toggleCollecting() {
        isCollecting.toggle()
    }

    /// Adds an item to the end of the queue. Copies made while collecting may repeat
    /// (you might paste the same thing twice); `allowDuplicate: false` is used for → in the panel.
    @discardableResult
    func push(_ id: UUID, allowDuplicate: Bool = true) -> Bool {
        guard allowDuplicate || !queue.contains(id) else { return false }
        queue.append(id)
        return true
    }

    func remove(_ id: UUID) {
        if let idx = queue.lastIndex(of: id) { queue.remove(at: idx) }
    }

    func contains(_ id: UUID) -> Bool { queue.contains(id) }

    func popNext() -> UUID? {
        queue.isEmpty ? nil : queue.removeFirst()
    }

    /// Drops queued IDs whose items no longer exist in history.
    func prune(keeping valid: Set<UUID>) {
        let kept = queue.filter(valid.contains)
        if kept.count != queue.count { queue = kept }
    }

    func clear() {
        queue.removeAll()
        isCollecting = false
    }

    private func save() {
        defaults.set(queue.map(\.uuidString), forKey: Keys.queue)
        defaults.set(isCollecting, forKey: Keys.collecting)
    }
}
