import AppKit

/// Pasta's menu bar glyph: a clipboard with a spaghetti twirl, drawn as an 18×18 pt template
/// image so macOS tints it for light/dark menu bars and the highlighted state.
enum MenuBarIcon {
    enum State { case normal, paused, collecting }

    private static var cache: [State: NSImage] = [:]

    static func image(_ state: State) -> NSImage {
        if let hit = cache[state] { return hit }
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            draw(state)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Pasta"
        cache[state] = image
        return image
    }

    private static func draw(_ state: State) {
        NSColor.black.set()

        let board = NSBezierPath(roundedRect: NSRect(x: 2.75, y: 0.75, width: 12.5, height: 14.5), xRadius: 2.6, yRadius: 2.6)
        board.lineWidth = 1.5
        board.stroke()
        NSBezierPath(roundedRect: NSRect(x: 6, y: 13, width: 6, height: 3.6), xRadius: 1.2, yRadius: 1.2).fill()

        if state == .paused {
            NSBezierPath(roundedRect: NSRect(x: 6.3, y: 4, width: 1.8, height: 6.5), xRadius: 0.6, yRadius: 0.6).fill()
            NSBezierPath(roundedRect: NSRect(x: 9.9, y: 4, width: 1.8, height: 6.5), xRadius: 0.6, yRadius: 0.6).fill()
            return
        }

        // Spaghetti twirl (Archimedean spiral).
        let center = NSPoint(x: 9, y: 7.2)
        let swirl = NSBezierPath()
        let turns = 1.7, steps = 140
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let angle = t * turns * 2 * .pi + 0.6
            let radius = 0.9 + t * 3.5
            let point = NSPoint(x: center.x + CGFloat(cos(angle) * radius), y: center.y + CGFloat(sin(angle) * radius * 0.92))
            i == 0 ? swirl.move(to: point) : swirl.line(to: point)
        }
        swirl.lineWidth = 1.15
        swirl.lineCapStyle = .round
        swirl.lineJoinStyle = .round
        swirl.stroke()

        if state == .collecting {
            // Badge with a clear ring so it stays separate from the clipboard outline.
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: NSRect(x: 11.7, y: 11.1, width: 7.6, height: 7.6)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSBezierPath(ovalIn: NSRect(x: 13.0, y: 12.4, width: 5, height: 5)).fill()
        }
    }
}
