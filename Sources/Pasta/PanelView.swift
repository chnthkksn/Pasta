import AppKit
import SwiftUI
import PastaCore

struct PanelActions {
    var paste: (ClipItem, _ plain: Bool) -> Void
    var copy: (ClipItem) -> Void
    var applyTransform: (ClipItem, TextTransform) -> Void
    var togglePin: (ClipItem) -> Void
    var delete: (ClipItem) -> Void
    var addToStack: (ClipItem) -> Void
    var removeFromStack: (ClipItem) -> Void
    var share: (ClipItem) -> Void
    var openSettings: () -> Void
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var stack: PasteStack
    let actions: PanelActions
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            filterBar
            Divider()
            HStack(spacing: 0) {
                if model.showPreview || model.transformMode {
                    list.frame(width: 330)
                    Divider()
                    detailPane
                } else {
                    list.frame(maxWidth: .infinity)
                }
            }
            Divider()
            footer
        }
        .frame(minWidth: 420, minHeight: 420)
        .background(VisualEffectBackground())
        .onAppear { searchFocused = true }
        .onChange(of: model.openToken) { searchFocused = true }
    }

    private var detailPane: some View {
                Group {
                    if model.transformMode, let item = model.selected, item.isTextual {
                        TransformPane(model: model, item: item)
                    } else if let item = model.selected {
                        PreviewPane(item: item, store: model.store)
                    } else {
                        EmptyState(hasQuery: !model.query.isEmpty)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Search Pasta", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 19))
                .focused($searchFocused)
            if stack.isCollecting || !stack.queue.isEmpty {
                Label("Queue \(stack.queue.count)", systemImage: "square.stack.3d.up.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                    .foregroundStyle(Color.accentColor)
                    .help("Sequential paste: \(stack.queue.count) item(s) queued. ⌃⌘V pastes the next one.")
            }
            Button(action: actions.openSettings) {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings (⌘,)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var filterBar: some View {
        HStack(spacing: 4) {
            ForEach(PanelModel.Filter.allCases) { f in
                Button {
                    model.filter = f
                } label: {
                    Text(f.rawValue)
                        .font(.system(size: 12, weight: model.filter == f ? .semibold : .regular))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(model.filter == f ? Color.accentColor.opacity(0.2) : .clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            if model.showPreview || model.transformMode {
                Text("\(model.results.count) item\(model.results.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.results.enumerated()), id: \.element.id) { index, item in
                        ClipRow(item: item, index: index, selected: index == model.selection,
                                queued: stack.queue.contains(item.id), store: model.store)
                            .id(item.id)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { actions.paste(item, false) }
                            .onTapGesture { model.selection = index }
                            .contextMenu { contextMenu(for: item) }
                    }
                }
                .padding(6)
            }
            .onChange(of: model.selection) {
                if let item = model.selected {
                    proxy.scrollTo(item.id)
                }
            }
        }
    }

    @ViewBuilder
    private func contextMenu(for item: ClipItem) -> some View {
        Button("Paste") { actions.paste(item, false) }
        if item.kind == .richText { Button("Paste as Plain Text") { actions.paste(item, true) } }
        Button("Copy") { actions.copy(item) }
        Button("Share…") { actions.share(item) }
        Divider()
        Button(item.pinned ? "Unpin" : "Pin") { actions.togglePin(item) }
        if stack.queue.contains(item.id) {
            Button("Remove from Queue") { actions.removeFromStack(item) }
        } else {
            Button("Add to Queue") { actions.addToStack(item) }
        }
        if item.isTextual {
            Menu("Transform & Paste") {
                ForEach(model.transforms) { t in
                    Button(t.name) { actions.applyTransform(item, t) }
                }
            }
        }
        if item.kind == .files {
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting(item.filePaths.map { URL(fileURLWithPath: $0) })
            }
        }
        Divider()
        Button("Delete", role: .destructive) { actions.delete(item) }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            if model.transformMode {
                hint("↩", "Apply & paste")
                hint("↑↓", "Choose")
                hint("esc", "Back")
            } else {
                hint("↩", "Paste")
                hint("⌘↩", "Transform")
                hint("␣", "Preview")
                hint("→", "Queue")
                if model.showPreview {
                    hint("⌘⌫", "Delete")
                    hint("⇧↩", "Share")
                    hint("⌥↩", "Plain")
                    hint("⌘P", "Pin")
                    hint("⌘←→", "Filter")
                }
            }
            Spacer()
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
            Text(label)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

// MARK: - Row

struct ClipRow: View {
    let item: ClipItem
    let index: Int
    let selected: Bool
    var queued: Bool = false
    let store: HistoryStore

    var body: some View {
        HStack(spacing: 10) {
            leading
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 4) {
                    if item.pinned {
                        Image(systemName: "pin.fill").font(.system(size: 9))
                    }
                    if queued {
                        Image(systemName: "square.stack.3d.up.fill").font(.system(size: 9))
                    }
                    Text(subtitle)
                        .lineLimit(1)
                }
                .font(.system(size: 11))
                .foregroundStyle(selected ? Color.white.opacity(0.8) : .secondary)
            }
            Spacer(minLength: 0)
            if index < 10 {
                Text(index == 9 ? "0" : "\(index + 1)")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary.opacity(0.7))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(selected ? Color.accentColor : Color.clear)
        )
    }

    @ViewBuilder
    private var leading: some View {
        if item.kind == .image, let url = store.imageURL(for: item), let image = ImageCache.shared.thumbnail(for: url) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 5))
        } else if let icon = AppIconCache.shared.icon(for: item.sourceBundleID) {
            Image(nsImage: icon).resizable()
        } else {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
        }
    }

    private var symbol: String {
        switch item.kind {
        case .text: return item.isLink ? "link" : "doc.plaintext"
        case .richText: return "doc.richtext"
        case .image: return "photo"
        case .files: return "folder"
        }
    }

    private var subtitle: String {
        var parts = [RelativeTime.string(for: item.lastUsed)]
        if let app = item.sourceAppName { parts.append(app) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Preview

struct PreviewPane: View {
    let item: ClipItem
    let store: HistoryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            metadata
                .padding(12)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .image:
            if let url = store.imageURL(for: item), let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Image file missing").foregroundStyle(.secondary).padding()
            }
        case .files:
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(item.filePaths, id: \.self) { path in
                        HStack(spacing: 8) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                .resizable().frame(width: 32, height: 32)
                            VStack(alignment: .leading) {
                                Text((path as NSString).lastPathComponent).font(.system(size: 13, weight: .medium))
                                Text(path).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .text, .richText:
            ScrollView {
                Text(previewText)
                    .font(.system(size: 12.5, design: item.isLink ? .default : .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        }
    }

    private var previewText: String {
        let limit = 20_000
        return item.text.count > limit ? String(item.text.prefix(limit)) + "\n\n…" : item.text
    }

    private var sizeDescription: String {
        let chars = item.text.count
        let lines = max(1, item.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count)
        return "\(chars.formatted()) character\(chars == 1 ? "" : "s") · \(lines.formatted()) line\(lines == 1 ? "" : "s")"
    }

    private var metadata: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            GridRow {
                Text("Source").foregroundStyle(.secondary)
                Text(item.sourceAppName ?? "Unknown")
            }
            GridRow {
                Text("Copied").foregroundStyle(.secondary)
                Text(item.created.formatted(date: .abbreviated, time: .shortened))
            }
            if item.isTextual {
                GridRow {
                    Text("Size").foregroundStyle(.secondary)
                    Text(sizeDescription)
                }
            }
        }
        .font(.system(size: 11))
    }
}

struct TransformPane: View {
    @ObservedObject var model: PanelModel
    let item: ClipItem

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(Array(model.transforms.enumerated()), id: \.element.id) { index, t in
                            HStack(spacing: 8) {
                                Image(systemName: t.symbol).frame(width: 18)
                                Text(t.name)
                                Spacer()
                            }
                            .font(.system(size: 12.5))
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .foregroundStyle(index == model.transformSelection ? Color.white : Color.primary)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(index == model.transformSelection ? Color.accentColor : .clear))
                            .contentShape(Rectangle())
                            .onTapGesture { model.transformSelection = index }
                            .id(t.id)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: model.transformSelection) {
                    if let t = model.selectedTransform { proxy.scrollTo(t.id) }
                }
            }
            .frame(width: 190)
            Divider()
            ScrollView {
                Text(preview)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
        }
    }

    private var preview: String {
        guard let t = model.selectedTransform else { return item.text }
        return t.apply(String(item.text.prefix(20_000)))
    }
}

struct EmptyState: View {
    let hasQuery: Bool
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: hasQuery ? "magnifyingglass" : "list.clipboard")
                .font(.system(size: 34, weight: .light))
            Text(hasQuery ? "No matches" : "Copy something to get started")
                .font(.system(size: 13))
        }
        .foregroundStyle(.secondary)
    }
}

// MARK: - Helpers

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

enum RelativeTime {
    static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    static func string(for date: Date) -> String {
        if Date().timeIntervalSince(date) < 10 { return "just now" }
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

@MainActor
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, NSImage>()

    func thumbnail(for url: URL) -> NSImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 96,
              ] as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

@MainActor
final class AppIconCache {
    static let shared = AppIconCache()
    private var cache: [String: NSImage?] = [:]

    func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let hit = cache[bundleID] { return hit }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
        cache[bundleID] = icon
        return icon
    }
}
