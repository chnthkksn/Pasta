import AppKit
import PastaCore
import Carbon.HIToolbox

struct KeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32
    var display: String

    static let defaultOpen = KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: UInt32(cmdKey | shiftKey), display: "⇧⌘V")
    static let defaultPasteNext = KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: UInt32(cmdKey | controlKey), display: "⌃⌘V")
    static let defaultToggleQueue = KeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: UInt32(cmdKey | controlKey), display: "⌃⌘C")

    init(keyCode: UInt32, carbonModifiers: UInt32, display: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.display = display
    }

    init(event: NSEvent) {
        let flags = event.modifierFlags
        var carbon: UInt32 = 0
        var symbols = ""
        if flags.contains(.control) { carbon |= UInt32(controlKey); symbols += "⌃" }
        if flags.contains(.option) { carbon |= UInt32(optionKey); symbols += "⌥" }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey); symbols += "⇧" }
        if flags.contains(.command) { carbon |= UInt32(cmdKey); symbols += "⌘" }
        self.keyCode = UInt32(event.keyCode)
        self.carbonModifiers = carbon
        self.display = symbols + KeyCombo.keyName(event)
    }

    private static func keyName(_ event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        default:
            return (event.charactersIgnoringModifiers ?? "?").uppercased()
        }
    }
}

struct ExcludedApp: Codable, Equatable, Hashable, Identifiable {
    var bundleID: String
    var name: String
    var id: String { bundleID }

    /// The installed app's name, falling back to the stored name or the bundle identifier.
    @MainActor var displayName: String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return name.isEmpty ? bundleID : name
    }
}

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let defaults = UserDefaults.standard

    @Published var historyLimit: Int { didSet { defaults.set(historyLimit, forKey: Keys.historyLimit) } }
    @Published var pasteOnSelect: Bool { didSet { defaults.set(pasteOnSelect, forKey: Keys.pasteOnSelect) } }
    @Published var ignoreConcealed: Bool { didSet { defaults.set(ignoreConcealed, forKey: Keys.ignoreConcealed) } }
    @Published var paused: Bool { didSet { defaults.set(paused, forKey: Keys.paused) } }
    @Published var captureImages: Bool { didSet { defaults.set(captureImages, forKey: Keys.captureImages) } }
    @Published var excludedApps: [ExcludedApp] { didSet { save(excludedApps, Keys.excludedApps) } }
    @Published var openHotKey: KeyCombo { didSet { save(openHotKey, Keys.openHotKey) } }
    @Published var pasteNextHotKey: KeyCombo { didSet { save(pasteNextHotKey, Keys.pasteNextHotKey) } }
    @Published var toggleQueueHotKey: KeyCombo { didSet { save(toggleQueueHotKey, Keys.toggleQueueHotKey) } }
    @Published var didPromptAccessibility: Bool { didSet { defaults.set(didPromptAccessibility, forKey: Keys.didPromptAX) } }

    static let defaultExcluded: [ExcludedApp] = [
        // Common password managers, by bundle identifier. Names are resolved from the installed app.
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "org.keepassxc.keepassxc", "com.apple.keychainaccess", "com.apple.Passwords",
    ].map { ExcludedApp(bundleID: $0, name: "") }

    private enum Keys {
        static let historyLimit = "historyLimit"
        static let pasteOnSelect = "pasteOnSelect"
        static let ignoreConcealed = "ignoreConcealed"
        static let paused = "paused"
        static let captureImages = "captureImages"
        static let excludedApps = "excludedApps"
        static let openHotKey = "openHotKey"
        static let pasteNextHotKey = "pasteNextHotKey"
        static let toggleQueueHotKey = "toggleQueueHotKey"
        static let didPromptAX = "didPromptAccessibility"
    }

    private init() {
        defaults.register(defaults: [
            Keys.historyLimit: 500,
            Keys.pasteOnSelect: true,
            Keys.ignoreConcealed: true,
            Keys.paused: false,
            Keys.captureImages: true,
        ])
        historyLimit = defaults.integer(forKey: Keys.historyLimit)
        pasteOnSelect = defaults.bool(forKey: Keys.pasteOnSelect)
        ignoreConcealed = defaults.bool(forKey: Keys.ignoreConcealed)
        paused = defaults.bool(forKey: Keys.paused)
        captureImages = defaults.bool(forKey: Keys.captureImages)
        didPromptAccessibility = defaults.bool(forKey: Keys.didPromptAX)
        excludedApps = Self.load(Keys.excludedApps, defaults) ?? Self.defaultExcluded
        openHotKey = Self.load(Keys.openHotKey, defaults) ?? .defaultOpen
        pasteNextHotKey = Self.load(Keys.pasteNextHotKey, defaults) ?? .defaultPasteNext
        toggleQueueHotKey = Self.load(Keys.toggleQueueHotKey, defaults) ?? .defaultToggleQueue
    }

    var excludedBundleIDs: Set<String> { Set(excludedApps.map(\.bundleID)) }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ key: String, _ defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
