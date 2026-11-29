// Draws the disk image window's background (640 × 400 pt, @1x and @2x): a drag arrow from Zenith to
// Applications and the one-time "Open Anyway" hint. Run: swift dmg_background.swift <out-dir>
// With a background picture Finder draws file names in black (even in dark mode), so each name
// sits on a light pill.
import AppKit

let out = CommandLine.arguments.dropFirst().first ?? "."
let W: CGFloat = 640, H: CGFloat = 400
let appX: CGFloat = 170, appsX: CGFloat = 470, iconY: CGFloat = 175   // icon centres, y from the top

func render(scale: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    let ctx = g.cgContext
    // Flip to y-down so the numbers match Finder's icon positions.
    ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)

    // Dark tile with the icon's warm glow spilling from the top centre.
    NSGradient(colors: [NSColor(white: 0.11, alpha: 1), NSColor(white: 0.05, alpha: 1)])!.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: 90)
    for (dx, c, r) in [(-140.0, NSColor(srgbRed: 1, green: 0.45, blue: 0.15, alpha: 0.35), 300.0),
                       (0, NSColor(srgbRed: 1, green: 0.25, blue: 0.45, alpha: 0.30), 320),
                       (150, NSColor(srgbRed: 0.45, green: 0.3, blue: 1, alpha: 0.35), 300)] {
        let grad = NSGradient(colors: [c, c.withAlphaComponent(0)])!
        grad.draw(fromCenter: NSPoint(x: W / 2 + dx, y: -40), radius: 0, toCenter: NSPoint(x: W / 2 + dx, y: -40), radius: r, options: [])
    }

    // A light pill behind each name (Finder centres it ~ 75 pt below the icon centre).
    for (x, w) in [(appX, 92.0), (appsX, 128.0)] {
        let pill = NSBezierPath(roundedRect: NSRect(x: x - w / 2, y: iconY + 64, width: w, height: 23), xRadius: 11.5, yRadius: 11.5)
        NSColor(white: 0.92, alpha: 0.92).setFill(); pill.fill()
    }

    // Arrow from Zenith to Applications; the head follows the curve's last tangent.
    let start = NSPoint(x: appX + 82, y: iconY), end = NSPoint(x: appsX - 84, y: iconY)
    let c1 = NSPoint(x: 280, y: iconY - 36), c2 = NSPoint(x: end.x - 40, y: iconY - 14)
    let arrow = NSBezierPath()
    arrow.move(to: start)
    arrow.curve(to: end, controlPoint1: c1, controlPoint2: c2)
    arrow.lineWidth = 4; arrow.lineCapStyle = .round
    NSColor(white: 1, alpha: 0.75).setStroke()
    arrow.setLineDash([0.5, 11], count: 2, phase: 0); arrow.stroke()
    let angle = atan2(end.y - c2.y, end.x - c2.x)
    ctx.saveGState()
    ctx.translateBy(x: end.x, y: end.y); ctx.rotate(by: angle)
    let head = NSBezierPath()
    head.move(to: NSPoint(x: -15, y: -11)); head.line(to: .zero); head.line(to: NSPoint(x: -15, y: 11))
    head.lineWidth = 4; head.lineCapStyle = .round; head.lineJoinStyle = .round; head.stroke()
    ctx.restoreGState()

    func text(_ s: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, width: CGFloat = W - 80) {
        let p = NSMutableParagraphStyle(); p.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                     .foregroundColor: NSColor(white: 1, alpha: alpha), .paragraphStyle: p]
        // AppKit text draws y-up; undo the flip locally.
        ctx.saveGState(); ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)
        (s as NSString).draw(with: NSRect(x: (W - width) / 2, y: H - y - size * 3, width: width, height: size * 3),
                             options: [.usesLineFragmentOrigin], attributes: attrs)
        ctx.restoreGState()
    }
    text("Drag Zenith to Applications", y: 40, size: 20, weight: .semibold, alpha: 0.95)
    // The one step people get wrong, with a shield so it reads as the important bit.
    if let shield = NSImage(systemSymbolName: "checkmark.shield.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold).applying(.init(paletteColors: [NSColor(srgbRed: 1, green: 0.62, blue: 0.35, alpha: 1)]))) {
        ctx.saveGState(); ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)
        shield.draw(in: NSRect(x: W / 2 - 9, y: H - 306, width: 18, height: 18))
        ctx.restoreGState()
    }
    text("First open: if macOS can't verify Zenith, click Done (not Move to Trash).", y: 318, size: 12.5, weight: .medium, alpha: 0.88)
    text("Then System Settings › Privacy & Security › Open Anyway. Only once.", y: 336, size: 12.5, weight: .regular, alpha: 0.85)

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for (scale, name) in [(1.0, "background.png"), (2.0, "background@2x.png")] {
    try! render(scale: scale).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
}
print("wrote background to \(out)")
