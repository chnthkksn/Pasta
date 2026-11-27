import AppKit
import ApplicationServices
import Carbon.HIToolbox

@MainActor
enum Paster {
    /// Writes an item to the general pasteboard.
    static func write(_ item: ClipItem, plainText: Bool, store: HistoryStore) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch item.kind {
        case .text:
            pb.setString(item.text, forType: .string)
        case .richText:
            if !plainText, let rtf = item.rtf { pb.setData(rtf, forType: .rtf) }
            pb.setString(item.text, forType: .string)
        case .image:
            guard let url = store.imageURL(for: item), let data = try? Data(contentsOf: url) else { return }
            pb.setData(data, forType: .png)
            if let tiff = NSImage(data: data)?.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        case .files:
            let urls = item.filePaths.map { URL(fileURLWithPath: $0) as NSURL }
            pb.writeObjects(urls)
            if plainText { pb.setString(item.text, forType: .string) }
        }
    }

    static func write(string: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(string, forType: .string)
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }
    private static var promptedThisLaunch = false

    @discardableResult
    static func requestAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Clears a stale Accessibility entry (e.g. one recorded for an older build of Pasta),
    /// then asks macOS to show the permission prompt again.
    static func resetAccessibility() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        task.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "io.github.chnthkksn.pasta"]
        try? task.run()
        task.waitUntilExit()
        requestAccessibility()
    }

    /// Sends ⌘V to the frontmost app. Requires Accessibility permission.
    static func sendPasteKeystroke(after delay: TimeInterval = 0.08) {
        guard isTrusted else {
            // The item is already on the clipboard; ask for permission once per launch, not on every paste.
            if !promptedThisLaunch {
                promptedThisLaunch = true
                requestAccessibility()
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let source = CGEventSource(stateID: .combinedSessionState)
            // Avoid physically held modifiers (e.g. from the hotkey) leaking into the paste.
            source?.setLocalEventsFilterDuringSuppressionState(
                [.permitLocalMouseEvents, .permitSystemDefinedEvents], state: .eventSuppressionStateSuppressionInterval)
            let key = CGKeyCode(kVK_ANSI_V)
            let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cgAnnotatedSessionEventTap)
            up?.post(tap: .cgAnnotatedSessionEventTap)
        }
    }
}
