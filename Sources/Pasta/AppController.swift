import AppKit
import Combine
import PastaCore

@MainActor
final class AppController: NSObject, NSMenuDelegate {
    let prefs = Preferences.shared
    let store = HistoryStore()
    let stack = PasteStack()
    private(set) lazy var monitor = ClipboardMonitor(store: store, prefs: prefs)
    private(set) lazy var panelModel = PanelModel(store: store, stack: stack)
    private(set) lazy var panel = PanelController(model: panelModel, stack: stack)
    private lazy var settings = SettingsWindowController(controller: self)

    private var statusItem: NSStatusItem!
    private var bag = Set<AnyCancellable>()

    private enum HotKeyID: UInt32 { case open = 1, pasteNext = 2, toggleQueue = 3 }

    func start() {
        store.limit = { [prefs] in prefs.historyLimit }
        store.prune()
        // Drop queued IDs whenever their items leave history (delete, clear, history limit).
        store.$items.sink { [weak self] items in
            self?.stack.prune(keeping: Set(items.map(\.id)))
        }.store(in: &bag)

        monitor.onCapture = { [weak self] item in
            guard let self, self.stack.isCollecting else { return }
            self.stack.push(item.id)
            self.updateStatusIcon()
        }
        monitor.start()

        panel.install(actions: PanelActions(
            paste: { [weak self] item, plain in self?.paste(item, plainText: plain) },
            copy: { [weak self] item in self?.paste(item, plainText: false, autoPaste: false) },
            applyTransform: { [weak self] item, t in
                self?.panelModel.rememberTransform(t)
                self?.paste(transformed: t.apply(item.text), from: item)
            },
            togglePin: { [weak self] item in self?.store.togglePin(item.id) },
            delete: { [weak self] item in self?.store.delete(item.id) },
            addToStack: { [weak self] item in
                guard let self, self.stack.push(item.id, allowDuplicate: false) else { NSSound.beep(); return }
            },
            removeFromStack: { [weak self] item in self?.stack.remove(item.id) },
            share: { [weak self] item in self?.share(item) },
            openSettings: { [weak self] in self?.openSettings() }
        ), stack: stack)

        setUpStatusItem()
        registerHotKeys()

        prefs.$openHotKey.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.registerHotKeys() }
        }.store(in: &bag)
        prefs.$pasteNextHotKey.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.registerHotKeys() }
        }.store(in: &bag)
        prefs.$toggleQueueHotKey.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.registerHotKeys() }
        }.store(in: &bag)
        stack.$isCollecting.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateStatusIcon() }
        }.store(in: &bag)
        prefs.$historyLimit.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.store.prune() }
        }.store(in: &bag)
        prefs.$paused.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateStatusIcon() }
        }.store(in: &bag)
        stack.$queue.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateStatusIcon() }
        }.store(in: &bag)

        if let error = store.storageError { showStorageError(error) }

        if prefs.pasteOnSelect, !Paster.isTrusted, !prefs.didPromptAccessibility {
            prefs.didPromptAccessibility = true
            showAccessibilityIntro()
        }
    }

    func stop() {}

    // MARK: Pasting

    func paste(_ item: ClipItem, plainText: Bool, autoPaste: Bool? = nil) {
        panel.hide()
        guard Paster.write(item, plainText: plainText, store: store) else { NSSound.beep(); return }
        monitor.ignoreCurrentContents()
        store.touch(item.id)
        if autoPaste ?? prefs.pasteOnSelect { Paster.sendPasteKeystroke() }
    }

    func paste(transformed text: String, from item: ClipItem) {
        panel.hide()
        Paster.write(string: text)
        monitor.ignoreCurrentContents()
        store.touch(item.id)
        if prefs.pasteOnSelect { Paster.sendPasteKeystroke() }
    }

    func pasteNextFromStack() {
        while let id = stack.popNext() {
            if let item = store.item(id: id) {
                log.info("Queue: pasting next item, \(self.stack.queue.count) left")
                paste(item, plainText: false, autoPaste: true)
                return
            }
        }
        log.info("Queue: empty")
        NSSound.beep()
    }

    func share(_ item: ClipItem) {
        var objects: [Any] = []
        switch item.kind {
        case .text, .richText:
            if item.isLink, let url = URL(string: item.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                objects = [url]
            } else {
                objects = [item.text]
            }
        case .image:
            if let url = store.imageURL(for: item), let image = NSImage(contentsOf: url) { objects = [image] }
        case .files:
            objects = item.filePaths.map { URL(fileURLWithPath: $0) }
        }
        guard !objects.isEmpty else { NSSound.beep(); return }
        panel.showSharePicker(for: objects)
    }

    // MARK: Hotkeys

    private func registerHotKeys() {
        let results = [
            ("open \(prefs.openHotKey.display)", HotKeyCenter.shared.register(id: HotKeyID.open.rawValue, combo: prefs.openHotKey) { [weak self] in
                self?.panel.toggle()
            }),
            ("paste next \(prefs.pasteNextHotKey.display)", HotKeyCenter.shared.register(id: HotKeyID.pasteNext.rawValue, combo: prefs.pasteNextHotKey) { [weak self] in
                self?.pasteNextFromStack()
            }),
            ("toggle queue \(prefs.toggleQueueHotKey.display)", HotKeyCenter.shared.register(id: HotKeyID.toggleQueue.rawValue, combo: prefs.toggleQueueHotKey) { [weak self] in
                self?.toggleStack()
            }),
        ]
        for (name, ok) in results {
            if ok { log.info("Hotkey registered: \(name, privacy: .public)") }
            else { log.error("Hotkey FAILED to register (taken by another app?): \(name, privacy: .public)") }
        }
        log.info("Accessibility trusted: \(Paster.isTrusted)")
    }

    // MARK: Status item

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusIcon()
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let state: MenuBarIcon.State
        if prefs.paused { state = .paused }
        else if stack.isCollecting { state = .collecting }
        else { state = .normal }
        button.image = MenuBarIcon.image(state)
        button.title = stack.queue.isEmpty ? "" : " \(stack.queue.count)"
        button.imagePosition = .imageLeading
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let open = NSMenuItem(title: "Quick Paste", action: #selector(openPanel), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        if let shortcut = NSMenuItem.shortcutLabel(prefs.openHotKey.display) { open.title += "    \(shortcut)" }
        menu.addItem(.separator())

        let recent = store.items.prefix(10)
        if recent.isEmpty {
            let empty = NSMenuItem(title: "No history yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for (i, item) in recent.enumerated() {
                let title = String(item.title.prefix(50)) + (item.title.count > 50 ? "…" : "")
                let mi = NSMenuItem(title: title, action: #selector(pasteRecent(_:)), keyEquivalent: i < 9 ? "\(i + 1)" : "")
                mi.keyEquivalentModifierMask = []
                mi.target = self
                mi.representedObject = item.id
                if item.kind == .image, let url = store.imageURL(for: item) {
                    mi.image = ImageCache.shared.thumbnail(for: url).map { resized($0, 18) }
                } else if let icon = AppIconCache.shared.icon(for: item.sourceBundleID) {
                    mi.image = resized(icon, 16)
                }
                menu.addItem(mi)
            }
        }
        menu.addItem(.separator())

        let stackItem = NSMenuItem(
            title: (stack.isCollecting ? "Stop Sequential Paste (\(stack.queue.count) queued)" : "Start Sequential Paste")
                + "    \(prefs.toggleQueueHotKey.display)",
            action: #selector(toggleStack), keyEquivalent: "")
        stackItem.target = self
        menu.addItem(stackItem)
        if !stack.queue.isEmpty {
            let next = NSMenuItem(title: "Paste Next from Queue    \(prefs.pasteNextHotKey.display)",
                                  action: #selector(pasteNext), keyEquivalent: "")
            next.target = self
            menu.addItem(next)
            let clear = NSMenuItem(title: "Clear Queue", action: #selector(clearStack), keyEquivalent: "")
            clear.target = self
            menu.addItem(clear)
        }

        let pause = NSMenuItem(title: prefs.paused ? "Resume Capturing" : "Pause Capturing",
                               action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        menu.addItem(pause)

        let clearHistory = NSMenuItem(title: "Clear History…", action: #selector(clearHistory), keyEquivalent: "")
        clearHistory.target = self
        menu.addItem(clearHistory)
        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let about = NSMenuItem(title: "About Pasta", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(NSMenuItem(title: "Quit Pasta", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func resized(_ image: NSImage, _ side: CGFloat) -> NSImage {
        let copy = image.copy() as! NSImage
        copy.size = NSSize(width: side, height: side)
        return copy
    }

    @objc private func openPanel() { panel.show() }

    @objc private func pasteRecent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let item = store.item(id: id) else { return }
        paste(item, plainText: false)
    }

    @objc private func toggleStack() {
        stack.toggleCollecting()
        updateStatusIcon()
    }

    @objc private func pasteNext() { pasteNextFromStack() }

    @objc private func clearStack() {
        stack.clear()
        updateStatusIcon()
    }

    @objc private func togglePause() { prefs.paused.toggle() }

    @objc func clearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "Pinned items are kept. This can't be undone."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { store.clear(keepPinned: true) }
    }

    @objc func openSettings() {
        panel.hide()
        settings.show()
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(
                string: "A free, open-source clipboard manager for macOS.\ngithub.com/chnthkksn/Pasta",
                attributes: [.font: NSFont.systemFont(ofSize: 11)]),
        ])
    }

    private func showStorageError(_ error: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Pasta can't save your clipboard history"
        alert.informativeText = """
        The history file in \(store.directory.path) couldn't be opened or read, so new copies \
        will be lost when Pasta quits.

        \(error)
        """
        alert.addButton(withTitle: "Show in Finder")
        alert.addButton(withTitle: "OK")
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(store.directory) }
    }

    private func showAccessibilityIntro() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Let Pasta paste for you"
        alert.informativeText = """
        Pasta lives in your menu bar. Press \(prefs.openHotKey.display) anywhere to open your clipboard history.

        To paste straight into the app you're using, macOS needs you to allow Pasta under \
        System Settings › Privacy & Security › Accessibility. Without it, Pasta still copies the item and you press ⌘V yourself.
        """
        alert.addButton(withTitle: "Open Accessibility Settings")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn { Paster.requestAccessibility() }
    }
}

extension NSMenuItem {
    static func shortcutLabel(_ s: String) -> String? { s.isEmpty ? nil : s }
}
