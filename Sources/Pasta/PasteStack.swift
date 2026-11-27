import Foundation

/// Paste Stack: collect several clips, then paste them back one after another in order.
@MainActor
final class PasteStack: ObservableObject {
    @Published var isCollecting = false
    @Published private(set) var queue: [UUID] = []

    func toggleCollecting() {
        isCollecting.toggle()
        if isCollecting { queue.removeAll() }
    }

    func push(_ id: UUID) {
        queue.append(id)
    }

    func remove(_ id: UUID) {
        if let idx = queue.lastIndex(of: id) { queue.remove(at: idx) }
    }

    func contains(_ id: UUID) -> Bool { queue.contains(id) }

    func popNext() -> UUID? {
        queue.isEmpty ? nil : queue.removeFirst()
    }

    func clear() {
        queue.removeAll()
        isCollecting = false
    }
}
