import AppKit
import Combine
import PastaCore

@MainActor
final class PanelModel: ObservableObject {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", pinned = "Pinned", text = "Text", links = "Links", images = "Images", files = "Files"
        var id: String { rawValue }

        func includes(_ item: ClipItem) -> Bool {
            switch self {
            case .all: return true
            case .pinned: return item.pinned
            case .text: return item.isTextual && !item.isLink
            case .links: return item.isLink
            case .images: return item.kind == .image
            case .files: return item.kind == .files
            }
        }
    }

    @Published var query = ""
    @Published var filter: Filter = .all
    @Published var selection = 0
    @Published private(set) var results: [ClipItem] = []
    @Published var transformMode = false
    @Published var transformSelection = 0
    /// Compact list by default; space toggles the preview pane.
    @Published var showPreview = false
    /// Bumped every time the panel opens so the view can re-focus the search field.
    @Published var openToken = 0

    let store: HistoryStore
    let stack: PasteStack
    let transforms = TextTransforms.all
    private var bag = Set<AnyCancellable>()
    /// Search-ready (folded) text per clip. Clip text never changes, so entries stay valid.
    private var searchCache: [UUID: String] = [:]

    init(store: HistoryStore, stack: PasteStack) {
        self.store = store
        self.stack = stack
        Publishers.CombineLatest3(store.$items, $query.removeDuplicates(), $filter)
            .sink { [weak self] items, query, filter in
                self?.recompute(items: items, query: query, filter: filter)
            }
            .store(in: &bag)
    }

    var selected: ClipItem? { results.indices.contains(selection) ? results[selection] : nil }
    var selectedTransform: TextTransform? {
        transforms.indices.contains(transformSelection) ? transforms[transformSelection] : nil
    }

    var lastTransform: TextTransform? {
        let id = UserDefaults.standard.string(forKey: "lastTransformID")
        return transforms.first { $0.id == id }
    }

    func rememberTransform(_ t: TextTransform) {
        UserDefaults.standard.set(t.id, forKey: "lastTransformID")
    }

    func enterTransformMode() {
        transformSelection = lastTransform.flatMap { t in transforms.firstIndex { $0.id == t.id } } ?? 0
        transformMode = true
    }

    func reset() {
        query = ""
        filter = .all
        selection = 0
        transformMode = false
        transformSelection = 0
        openToken &+= 1
    }

    func move(_ delta: Int) {
        if transformMode {
            transformSelection = clamp(transformSelection + delta, count: transforms.count)
        } else {
            selection = clamp(selection + delta, count: results.count)
        }
    }

    func cycleFilter(_ delta: Int) {
        let all = Filter.allCases
        let idx = all.firstIndex(of: filter) ?? 0
        filter = all[(idx + delta + all.count) % all.count]
    }

    private func clamp(_ value: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(value, 0), count - 1)
    }

    private func searchText(for item: ClipItem) -> String {
        if let hit = searchCache[item.id] { return hit }
        // Text first (trimmed to the searchable length), then the source app name.
        let prepared = FuzzyMatch.prepare(item.text) + " " + FuzzyMatch.prepare(item.sourceAppName ?? "")
        searchCache[item.id] = prepared
        return prepared
    }

    private func recompute(items: [ClipItem], query: String, filter: Filter) {
        let previousID = selected?.id
        let filtered = items.filter(filter.includes)
        let q = FuzzyMatch.Query(query)
        if q.isEmpty {
            results = filtered
        } else {
            if searchCache.count > items.count * 2 {
                let live = Set(items.map(\.id))
                searchCache = searchCache.filter { live.contains($0.key) }
            }
            results = filtered
                .enumerated()
                .compactMap { offset, item -> (Int, Int, ClipItem)? in
                    guard let score = FuzzyMatch.score(q, prepared: searchText(for: item)) else { return nil }
                    return (score, offset, item)
                }
                .sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }
                .map(\.2)
        }
        // @Published sinks fire before the property is updated, so comparing against
        // self.query/self.filter tells us whether only the items changed.
        if let previousID, query == self.query, filter == self.filter,
           let idx = results.firstIndex(where: { $0.id == previousID }) {
            selection = idx
        } else {
            selection = 0
        }
    }
}
