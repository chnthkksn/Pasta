import AppKit
import PastaCore
import ApplicationServices
import Carbon.HIToolbox
import os

let log = Logger(subsystem: "io.github.chnthkksn.pasta", category: "app")

@MainActor
enum Paster {
    /// Writes an item to the general pasteboard. Returns false, leaving the pasteboard
    /// untouched, when an image item's file is missing.
    @discardableResult
    static func write(_ item: ClipItem, plainText: Bool, store: HistoryStore) -> Bool {
        let pb = NSPasteboard.general
        var imageData: Data?
        if item.kind == .image {
            guard let url = store.imageURL(for: item), let data = try? Data(contentsOf: url) else { return false }
            imageData = data
        }
        pb.clearContents()
        switch item.kind {
        case .text:
            pb.setString(item.text, forType: .string)
        case .richText:
            if !plainText, let rtf = item.rtf { pb.setData(rtf, forType: .rtf) }
            pb.setString(item.text, forType: .string)
        case .image:
            guard let data = imageData else { break }
            pb.setData(data, forType: .png)
            if let tiff = NSImage(data: data)?.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        case .files:
            let urls = item.filePaths.map { URL(fileURLWithPath: $0) as NSURL }
            pb.writeObjects(urls)
            if plainText { pb.setString(item.text, forType: .string) }
        }
        return true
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
    ///
    /// Waits until ⌃, ⌥ and ⇧ are physically released first: when triggered from a global
    /// hotkey such as ⌃⌘V the user is still holding those keys, and macOS would merge them
    /// into our synthetic event (turning ⌘V into ⌃⌘V, which is the hotkey itself).
    static func sendPasteKeystroke(after delay: TimeInterval = 0.05) {
        guard isTrusted else {
            log.notice("Paste skipped: Accessibility permission not granted")
            // The item is already on the clipboard; ask for permission once per launch, not on every paste.
            if !promptedThisLaunch {
                promptedThisLaunch = true
                requestAccessibility()
            }
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            let deadline = Date().addingTimeInterval(2)
            while modifiersHeld(), Date() < deadline {
                try? await Task.sleep(for: .milliseconds(15))
            }
            postCommandV()
        }
    }

    private static func modifiersHeld() -> Bool {
        !CGEventSource.flagsState(.hidSystemState)
            .intersection([.maskControl, .maskAlternate, .maskShift])
            .isEmpty
    }

    private static func postCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents], state: .eventSuppressionStateSuppressionInterval)
        let key = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
        log.info("Posted ⌘V")
    }
}
