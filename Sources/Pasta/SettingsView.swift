import AppKit
import PastaCore
import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private unowned let controller: AppController

    init(controller: AppController) {
        self.controller = controller
    }

    func show() {
        if window == nil {
            let view = SettingsView(prefs: controller.prefs, store: controller.store,
                                    clearHistory: { [weak controller] in controller?.clearHistory() })
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "Pasta Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var store: HistoryStore
    let clearHistory: () -> Void

    var body: some View {
        TabView {
            GeneralSettings(prefs: prefs, store: store, clearHistory: clearHistory)
                .tabItem { Label("General", systemImage: "gearshape") }
            ShortcutSettings(prefs: prefs)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
            PrivacySettings(prefs: prefs)
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
        }
        .frame(width: 500, height: 400)
        .padding(.top, 8)
    }
}

struct GeneralSettings: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var store: HistoryStore
    let clearHistory: () -> Void
    @StateObject private var state = GeneralState()

    var body: some View {
        Form {
            Section {
                Toggle("Launch Pasta at login", isOn: $state.launchAtLogin)
                    .onChange(of: state.launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            state.launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle("Paste automatically after choosing an item", isOn: $prefs.pasteOnSelect)
                if prefs.pasteOnSelect {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: state.trusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(state.trusted ? .green : .orange)
                            Text(state.trusted ? "Accessibility access granted" : "Needs Accessibility access to paste")
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !state.trusted {
                                Button("Grant…") { Paster.requestAccessibility() }
                                Button("Reset") { Paster.resetAccessibility() }
                            }
                        }
                        if !state.trusted {
                            Text("Already switched on in System Settings? macOS is remembering an older copy of Pasta. Click Reset, then switch Pasta on again.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .font(.callout)
                }
            }
            Section("History") {
                Picker("Keep up to", selection: $prefs.historyLimit) {
                    ForEach([100, 250, 500, 1000, 2500, 5000], id: \.self) { Text("\($0) items").tag($0) }
                }
                Toggle("Save copied images", isOn: $prefs.captureImages)
                HStack {
                    Text("\(store.items.count) items stored · \(store.items.filter(\.pinned).count) pinned")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.open(store.directory) }
                    Button("Clear History…", action: clearHistory)
                }
            }
        }
        .formStyle(.grouped)
        // Re-check when Pasta becomes active, e.g. coming back from System Settings. A timer here
        // would keep firing after the window closes, because the window is kept for reuse.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.trusted = Paster.isTrusted
        }
    }
}

struct ShortcutSettings: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                LabeledContent("Quick Paste") { HotKeyRecorder(combo: $prefs.openHotKey) }
                LabeledContent("Toggle sequential paste") { HotKeyRecorder(combo: $prefs.toggleQueueHotKey) }
                LabeledContent("Paste next from queue") { HotKeyRecorder(combo: $prefs.pasteNextHotKey) }
            } footer: {
                Text("Click a shortcut, then press the new combination. Esc cancels.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Inside Quick Paste") {
                shortcutRow("↩", "Paste")
                shortcutRow("1 – 9, 0", "Paste one of the last ten items")
                shortcutRow("⌘↩", "Choose a transform, then paste")
                shortcutRow("⇧⌘↩", "Paste with last transform")
                shortcutRow("⇧↩", "Share")
                shortcutRow("⌥↩", "Paste as plain text")
                shortcutRow("⌥⌘↩", "Copy without pasting")
                shortcutRow("space", "Show / hide preview")
                shortcutRow("→ / ←", "Add to / remove from sequential queue")
                shortcutRow("⌘← / ⌘→", "Previous / next filter")
                shortcutRow("⌘P", "Pin / unpin")
                shortcutRow("⌫ / ⌘⌫", "Delete (⌫ while the search field is empty)")
                shortcutRow("type", "Search")
            }
        }
        .formStyle(.grouped)
    }

    private func shortcutRow(_ keys: String, _ text: String) -> some View {
        LabeledContent(text) {
            Text(keys).font(.system(.body, design: .rounded)).foregroundStyle(.secondary)
        }
    }
}

struct HotKeyRecorder: View {
    @Binding var combo: KeyCombo
    @StateObject private var state = RecorderState()

    var body: some View {
        Button(state.recording ? "Press shortcut…" : combo.display) {
            state.recording ? stop() : start()
        }
        .frame(minWidth: 110)
        .onDisappear(perform: stop)
    }

    private func start() {
        state.recording = true
        state.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !mods.isEmpty, mods != .shift else { NSSound.beep(); return nil }
            combo = KeyCombo(event: event)
            stop()
            return nil
        }
    }

    private func stop() {
        state.recording = false
        if let monitor = state.monitor { NSEvent.removeMonitor(monitor) }
        state.monitor = nil
    }
}

struct PrivacySettings: View {
    @ObservedObject var prefs: Preferences
    @StateObject private var state = SelectionState()

    var body: some View {
        Form {
            Section {
                Toggle("Pause capturing", isOn: $prefs.paused)
                Toggle("Ignore passwords and other concealed clipboard data", isOn: $prefs.ignoreConcealed)
            } footer: {
                Text("Password managers mark secrets as concealed; Pasta never records them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Never record copies from these apps") {
                List(selection: $state.selection) {
                    ForEach(prefs.excludedApps) { app in
                        HStack {
                            if let icon = AppIconCache.shared.icon(for: app.bundleID) {
                                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                            }
                            Text(app.displayName)
                            Spacer()
                            Text(app.bundleID).font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(app.id)
                    }
                }
                .frame(minHeight: 120)
                HStack {
                    Button("Add App…", action: addApp)
                    Button("Remove") {
                        prefs.excludedApps.removeAll { $0.id == state.selection }
                        state.selection = nil
                    }
                    .disabled(state.selection == nil)
                    Spacer()
                    Button("Restore Defaults") { prefs.excludedApps = Preferences.defaultExcluded }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  !prefs.excludedApps.contains(where: { $0.bundleID == id }) else { continue }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            prefs.excludedApps.append(ExcludedApp(bundleID: id, name: name))
        }
    }
}

// SwiftUI's @State is a compiler macro on recent SDKs whose plugin ships only with Xcode.
// Using small observable holders keeps Pasta buildable with just the Command Line Tools.
@MainActor final class GeneralState: ObservableObject {
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var trusted = Paster.isTrusted
}

@MainActor final class RecorderState: ObservableObject {
    @Published var recording = false
    var monitor: Any?
}

@MainActor final class SelectionState: ObservableObject {
    @Published var selection: ExcludedApp.ID?
}
