import AppKit
import Combine
import Carbon.HIToolbox
import SwiftUI

/// A borderless, non-activating panel: it takes keyboard focus without stealing
/// "frontmost app" status, so pasting goes straight back to the app you were using.
final class PastaPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    let model: PanelModel
    private let panel: PastaPanel
    private var keyMonitor: Any?
    private var bag = Set<AnyCancellable>()
    var actions: PanelActions!

    init(model: PanelModel, stack: PasteStack) {
        self.model = model
        panel = PastaPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 520),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        super.init()

        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.delegate = self
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].forEach {
            panel.standardWindowButton($0)?.isHidden = true
        }
        _ = stack
        model.$showPreview.combineLatest(model.$transformMode)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateWidth(animated: true) }
            .store(in: &bag)
    }

    func install(actions: PanelActions, stack: PasteStack) {
        self.actions = actions
        let hosting = NSHostingView(rootView: PanelView(model: model, stack: stack, actions: actions))
        panel.contentView = Self.makeGlassContainer(around: hosting)
    }

    static let cornerRadius: CGFloat = 18

    /// Liquid Glass on macOS 26+, translucent HUD blur on older systems.
    private static func makeGlassContainer(around content: NSView) -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = cornerRadius
            glass.contentView = content
            return glass
        }
        #endif
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = cornerRadius
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        content.translatesAutoresizingMaskIntoConstraints = false
        blur.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
            content.topAnchor.constraint(equalTo: blur.topAnchor),
            content.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
        ])
        return blur
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() { isVisible ? hide() : show() }

    func show() {
        model.reset()
        positionOnActiveScreen()
        updateWidth(animated: false)
        panel.makeKeyAndOrderFront(nil)
        startKeyMonitor()
    }

    func hide() {
        stopKeyMonitor()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    private func positionOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        var frame = panel.frame
        frame.size.width = min(frame.width, visible.width - 40)
        frame.size.height = min(frame.height, visible.height - 40)
        frame.origin.x = visible.midX - frame.width / 2
        frame.origin.y = visible.minY + (visible.height - frame.height) * 0.62
        panel.setFrame(frame, display: false)
    }

    // MARK: Keyboard

    private func startKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func stopKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Returns true when the event was consumed.
    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let cmd = flags.contains(.command)
        let shift = flags.contains(.shift)
        let option = flags.contains(.option)
        let searchEmpty = model.query.isEmpty

        switch Int(event.keyCode) {
        case kVK_Escape:
            if model.transformMode { model.transformMode = false } else { hide() }
            return true
        case kVK_DownArrow:
            model.move(cmd ? 10_000 : 1); return true
        case kVK_UpArrow:
            model.move(cmd ? -10_000 : -1); return true
        case kVK_PageDown:
            model.move(8); return true
        case kVK_PageUp:
            model.move(-8); return true
        case kVK_Tab:
            if !model.transformMode { model.cycleFilter(shift ? -1 : 1) }
            return true
        case kVK_LeftArrow, kVK_RightArrow:
            let right = Int(event.keyCode) == kVK_RightArrow
            if cmd {                                   // ⌘← / ⌘→  cycle filters
                if !model.transformMode { model.cycleFilter(right ? 1 : -1) }
                return true
            }
            guard searchEmpty, flags.isEmpty, !model.transformMode, let item = model.selected else { return false }
            right ? actions.addToStack(item) : actions.removeFromStack(item)  // → / ←  queue
            return true
        case kVK_Space:
            guard searchEmpty, flags.isEmpty, !model.transformMode else { return false }
            model.showPreview.toggle()                 // space  preview
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let item = model.selected else { NSSound.beep(); return true }
            if model.transformMode {
                if let t = model.selectedTransform { actions.applyTransform(item, t) }
            } else if cmd && shift {                   // ⇧⌘↩  paste with last filter
                if item.isTextual, let t = model.lastTransform { actions.applyTransform(item, t) } else { NSSound.beep() }
            } else if cmd && option {                  // ⌥⌘↩  copy only
                actions.copy(item)
            } else if cmd {                            // ⌘↩  choose filter
                if item.isTextual { model.enterTransformMode() } else { NSSound.beep() }
            } else if shift {                          // ⇧↩  share
                actions.share(item)
            } else {                                   // ↩ / ⌥↩  paste / paste plain
                actions.paste(item, option)
            }
            return true
        case kVK_Delete, kVK_ForwardDelete:
            // ⌘⌫ always deletes; plain ⌫ deletes while the search field is empty.
            guard cmd || (flags.isEmpty && searchEmpty && !model.transformMode) else { return false }
            if let item = model.selected { actions.delete(item) } else { NSSound.beep() }
            return true
        default:
            break
        }

        // 1–9, 0: paste one of the last ten clippings (only while the search field is empty).
        if flags.isEmpty, searchEmpty, !model.transformMode,
           let ch = event.charactersIgnoringModifiers, let digit = Int(ch), ch.count == 1 {
            pasteByPosition(digit == 0 ? 9 : digit - 1, plain: false)
            return true
        }

        guard cmd, let chars = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch chars {
        case "p":
            if let item = model.selected { actions.togglePin(item) }
        case "t":
            if let item = model.selected, item.isTextual { model.enterTransformMode() } else { NSSound.beep() }
        case "s":
            if let item = model.selected { actions.addToStack(item) }
        case "y":
            model.showPreview.toggle()
        case ",":
            actions.openSettings()
        case "w":
            hide()
        case "1", "2", "3", "4", "5", "6", "7", "8", "9", "0":
            let digit = Int(chars)!
            pasteByPosition(digit == 0 ? 9 : digit - 1, plain: option)
        default:
            return false // let ⌘A/⌘C/⌘V/⌘X/⌘Z reach the search field
        }
        return true
    }

    private func pasteByPosition(_ index: Int, plain: Bool) {
        if model.results.indices.contains(index) { actions.paste(model.results[index], plain) } else { NSSound.beep() }
    }

    // MARK: Sharing

    func showSharePicker(for objects: [Any]) {
        guard let view = panel.contentView else { return }
        let picker = NSSharingServicePicker(items: objects)
        let anchor = NSRect(x: view.bounds.midX - 1, y: view.bounds.midY, width: 2, height: 2)
        picker.show(relativeTo: anchor, of: view, preferredEdge: .maxX)
    }

    // MARK: Sizing

    /// Compact list normally; widens when the preview or transform pane is showing.
    private func updateWidth(animated: Bool) {
        let wide = model.showPreview || model.transformMode
        let width: CGFloat = wide ? 780 : 440
        var frame = panel.frame
        guard abs(frame.width - width) > 1 else { return }
        frame.origin.x += (frame.width - width) / 2
        frame.size.width = width
        panel.setFrame(frame, display: true, animate: animated)
    }
}
