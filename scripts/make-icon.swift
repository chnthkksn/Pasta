// Renders the Pasta app icon: a clipboard (pasting) holding a nest of spaghetti (pasta).
// Usage: swift scripts/make-icon.swift <output-dir>   → <output-dir>/AppIcon.iconset
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = out.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

/// Deterministic pseudo-random numbers so every render is identical.
struct LCG {
    var state: UInt64
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((state >> 33) % 10_000) / 10_000
    }
}

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    let s = CGFloat(px)

    // Icon body (macOS squircle-ish rounded rect) with drop shadow.
    let inset = s * 0.1
    let body = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let bodyPath = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: body.minX + x * body.width, y: body.minY + y * body.height) }
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
        NSRect(x: body.minX + x * body.width, y: body.minY + y * body.height, width: w * body.width, height: h * body.height)
    }
    let u = body.width

    NSGraphicsContext.current?.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = s * 0.025
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    shadow.set()
    rgb(0xE5483B).setFill()
    bodyPath.fill()
    NSGraphicsContext.current?.restoreGraphicsState()
    NSGradient(colors: [rgb(0xFFA94D), rgb(0xE8432F), rgb(0xC92A2A)])!.draw(in: bodyPath, angle: -75)

    NSGraphicsContext.current?.saveGraphicsState()
    bodyPath.addClip()

    // Clipboard board.
    let board = NSBezierPath(roundedRect: r(0.17, 0.08, 0.66, 0.76), xRadius: u * 0.07, yRadius: u * 0.07)
    NSGraphicsContext.current?.saveGraphicsState()
    let boardShadow = NSShadow()
    boardShadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    boardShadow.shadowBlurRadius = u * 0.03
    boardShadow.shadowOffset = NSSize(width: 0, height: -u * 0.015)
    boardShadow.set()
    rgb(0xB5753F).setFill()
    board.fill()
    NSGraphicsContext.current?.restoreGraphicsState()
    NSGradient(colors: [rgb(0xD39558), rgb(0xA96A35)])!.draw(in: board, angle: -90)

    // Paper.
    let paper = NSBezierPath(roundedRect: r(0.22, 0.13, 0.56, 0.64), xRadius: u * 0.035, yRadius: u * 0.035)
    NSGradient(colors: [rgb(0xFFFDF7), rgb(0xF3ECDD)])!.draw(in: paper, angle: -90)

    // Metal clip.
    let clip = NSBezierPath(roundedRect: r(0.36, 0.72, 0.28, 0.12), xRadius: u * 0.035, yRadius: u * 0.035)
    NSGradient(colors: [rgb(0xE9EDF2), rgb(0x9AA5B1)])!.draw(in: clip, angle: -90)
    rgb(0x5C6670, 0.6).setStroke()
    clip.lineWidth = u * 0.006
    clip.stroke()
    let hole = NSBezierPath(roundedRect: r(0.455, 0.785, 0.09, 0.035), xRadius: u * 0.017, yRadius: u * 0.017)
    rgb(0x6B4423).setFill()
    hole.fill()

    // Spaghetti nest: overlapping loops, darker underlay strands first for depth.
    let center = p(0.5, 0.43)
    let radius = u * 0.2
    var rng = LCG(state: 42)
    var loops: [NSBezierPath] = []
    for i in 0..<16 {
        let angle = CGFloat(i) / 16 * .pi * 2 + rng.next() * 0.4
        let rx = radius * (0.55 + rng.next() * 0.45)
        let ry = radius * (0.3 + rng.next() * 0.35)
        let offset = radius * 0.28 * rng.next()
        let c = NSPoint(x: center.x + cos(angle) * offset, y: center.y + sin(angle) * offset * 0.8)
        let path = NSBezierPath(ovalIn: NSRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
        var t = AffineTransform()
        t.translate(x: c.x, y: c.y)
        t.rotate(byRadians: rng.next() * .pi)
        path.transform(using: t)
        loops.append(path)
    }
    for path in loops {
        path.lineWidth = u * 0.03
        rgb(0xC98A12).setStroke()
        path.stroke()
    }
    for path in loops {
        path.lineWidth = u * 0.019
        rgb(0xFFD45C).setStroke()
        path.stroke()
    }
    // Highlights.
    for path in loops.prefix(6) {
        path.lineWidth = u * 0.006
        rgb(0xFFF1B8, 0.9).setStroke()
        path.stroke()
    }

    // Tomato sauce blob.
    let sauce = NSBezierPath()
    let sc = p(0.5, 0.47)
    let bumps = 6
    for k in 0...bumps * 4 {
        let a = CGFloat(k) / CGFloat(bumps * 4) * .pi * 2
        let rad = u * 0.085 * (1 + 0.07 * sin(a * CGFloat(bumps)) + 0.03 * sin(a * 3 + 1))
        let pt = NSPoint(x: sc.x + cos(a) * rad, y: sc.y + sin(a) * rad * 0.8)
        k == 0 ? sauce.move(to: pt) : sauce.line(to: pt)
    }
    sauce.close()
    NSGradient(colors: [rgb(0xF0493E), rgb(0xB3201B)])!.draw(in: sauce, angle: -90)
    rgb(0xFFFFFF, 0.45).setFill()
    NSBezierPath(ovalIn: NSRect(x: sc.x - u * 0.045, y: sc.y + u * 0.015, width: u * 0.035, height: u * 0.02)).fill()

    // Basil leaf.
    let leaf = NSBezierPath()
    let l0 = p(0.53, 0.5), l1 = p(0.66, 0.6)
    leaf.move(to: l0)
    leaf.curve(to: l1, controlPoint1: p(0.56, 0.6), controlPoint2: p(0.61, 0.62))
    leaf.curve(to: l0, controlPoint1: p(0.65, 0.53), controlPoint2: p(0.59, 0.49))
    leaf.close()
    NSGradient(colors: [rgb(0x5FBF4A), rgb(0x2E8B2E)])!.draw(in: leaf, angle: -45)
    let vein = NSBezierPath()
    vein.move(to: l0)
    vein.curve(to: l1, controlPoint1: p(0.58, 0.56), controlPoint2: p(0.62, 0.59))
    vein.lineWidth = u * 0.005
    rgb(0xC8F0B0, 0.8).setStroke()
    vein.stroke()

    NSGraphicsContext.current?.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! render(px).write(to: iconset.appendingPathComponent("icon_\(name).png"))
}
print(iconset.path)
