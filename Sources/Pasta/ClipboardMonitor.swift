import AppKit
import PastaCore

/// Polls the general pasteboard and records new clips into the history store.
@MainActor
final class ClipboardMonitor {
    private let store: HistoryStore
    private let prefs: Preferences
    private var timer: Timer?
    private var lastChangeCount: Int
    /// The app in front, updated only after a pending copy has been credited to the app being left.
    private var front = NSWorkspace.shared.frontmostApplication
    var onCapture: ((ClipItem) -> Void)?

    private static let maxTextBytes = 5_000_000
    private static let maxImageBytes = 40_000_000

    init(store: HistoryStore, prefs: Preferences) {
        self.store = store
        self.prefs = prefs
        self.lastChangeCount = NSPasteboard.general.changeCount
    }

    // macOS has no "clipboard changed" notification, so Pasta checks the change counter.
    // To keep energy use negligible it checks quickly only while you're actively copying,
    // slows down when nothing has changed for a while, lets macOS coalesce the timer with
    // other wake-ups, and stops entirely while the display sleeps.
    private static let activeInterval: TimeInterval = 0.35
    private static let idleInterval: TimeInterval = 0.75
    private static let idleAfter: TimeInterval = 20
    private var lastChange = Date()
    private var currentInterval: TimeInterval = 0
    private var observers: [NSObjectProtocol] = []

    func start() {
        schedule(Self.activeInterval)
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.suspend() }
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resume() }
            },
            // A copy made just before switching apps belongs to the app being left, so check
            // the pasteboard before recording the new front app (excluded apps rely on this).
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if self.poll() { self.lastChange = Date() }
                    self.front = app
                }
            },
        ]
    }

    private func schedule(_ interval: TimeInterval) {
        guard interval != currentInterval || timer == nil else { return }
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval * 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        currentInterval = interval
    }

    private func suspend() {
        timer?.invalidate()
        timer = nil
    }

    private func resume() {
        lastChange = Date()
        currentInterval = 0
        schedule(Self.activeInterval)
        poll()
    }

    private func tick() {
        let changed = poll()
        if changed {
            lastChange = Date()
            schedule(Self.activeInterval)
        } else if Date().timeIntervalSince(lastChange) > Self.idleAfter {
            schedule(Self.idleInterval)
        }
    }

    /// Call after Pasta itself writes to the pasteboard so that write isn't recorded again.
    func ignoreCurrentContents() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    /// Returns true when the pasteboard changed since the last check.
    @discardableResult
    private func poll() -> Bool {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastChangeCount else { return false }
        lastChangeCount = count
        guard !prefs.paused else { return true }

        let types = pb.types ?? []
        if CaptureRule.shouldSkip(types: Set(types.map(\.rawValue)), sourceBundleID: front?.bundleIdentifier,
                                  ignoreConcealed: prefs.ignoreConcealed,
                                  excludedBundleIDs: prefs.excludedBundleIDs) { return true }

        // Background agents (e.g. system permission prompts) aren't meaningful sources.
        let source = front?.activationPolicy == .regular ? front : nil
        guard let item = capture(pb, types: types, app: source) else { return true }
        onCapture?(item)
        return true
    }

    private func capture(_ pb: NSPasteboard, types: [NSPasteboard.PasteboardType], app: NSRunningApplication?) -> ClipItem? {
        func finish(_ item: ClipItem) -> ClipItem {
            var item = item
            item.sourceBundleID = app?.bundleIdentifier
            item.sourceAppName = app?.localizedName
            store.add(item)
            return item
        }

        // 1. Files from Finder & co.
        if types.contains(.fileURL),
           let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            let paths = urls.map(\.path)
            let hash = ClipItem.hash("files", paths.joined(separator: "\n"))
            if let existing = store.bump(hash: hash) { return existing }
            return finish(ClipItem(kind: .files, text: paths.joined(separator: "\n"), filePaths: paths, contentHash: hash))
        }

        // 2. Text (optionally with rich-text formatting).
        if let str = pb.string(forType: .string), !str.isEmpty {
            guard str.utf8.count <= Self.maxTextBytes else { return nil }
            let hash = ClipItem.hash("text", str)
            if let existing = store.bump(hash: hash) { return existing }
            var rtf = pb.data(forType: .rtf)
            if let r = rtf, r.count > Self.maxTextBytes { rtf = nil }
            return finish(ClipItem(kind: rtf == nil ? .text : .richText, text: str, rtf: rtf, contentHash: hash))
        }

        // 3. Images.
        guard prefs.captureImages else { return nil }
        let pngData = pb.data(forType: .png)
        if let data = pngData ?? pb.data(forType: .tiff), data.count <= Self.maxImageBytes {
            let hash = ClipItem.hash(data: data)
            if let existing = store.bump(hash: hash) { return existing }
            // Read the size from the header; only non-PNG data is decoded and re-encoded.
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = props[kCGImagePropertyPixelWidth] as? Int,
                  let height = props[kCGImagePropertyPixelHeight] as? Int,
                  let png = pngData != nil ? data : NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
            else { return nil }
            let name = UUID().uuidString + ".png"
            do {
                try png.write(to: store.imagesDirectory.appendingPathComponent(name), options: .atomic)
            } catch {
                return nil
            }
            return finish(ClipItem(kind: .image, imageFile: name, imageWidth: width,
                                   imageHeight: height, contentHash: hash))
        }
        return nil
    }
}
