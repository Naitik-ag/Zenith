// Renders Zenith's app icon (1024 px master) with Core Graphics, then writes every size the
// asset catalog needs. Run: swift Tools/icon/make_icon.swift App/Assets.xcassets/AppIcon.appiconset
//
// Shipped mark (glow): the notch hanging from the top edge of a dark tile, spilling warm light.
// The other styles were the candidates it was chosen from (sunrise, arc, panel).
import AppKit
import CoreGraphics

// Usage: make_icon.swift <appiconset dir> [sunrise|glow|arc|panel]   (default: glow, the shipped style)
let out = CommandLine.arguments.dropFirst().first ?? "AppIcon.appiconset"
let style = CommandLine.arguments.dropFirst(2).first ?? "glow"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func squircle(_ r: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func sunrise() -> CGImage {
    let S: CGFloat = 1024
    let cs = CGColorSpace(name: CGColorSpace.displayP3)!
    let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // macOS icon grid: 824 pt body centred on the 1024 canvas, drop shadow below.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squircle(body, radius: 185)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(shape); ctx.setFillColor(CGColor(gray: 0.05, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    // Sky: deep indigo at the zenith to near-black at the horizon.
    let sky = CGGradient(colorsSpace: cs, colors: [
        CGColor(colorSpace: cs, components: [0.16, 0.17, 0.36, 1])!,
        CGColor(colorSpace: cs, components: [0.06, 0.06, 0.13, 1])!,
        CGColor(colorSpace: cs, components: [0.02, 0.02, 0.04, 1])!,
    ] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: [])
    // The rising sun's glow, low in the frame.
    let glow = CGGradient(colorsSpace: cs, colors: [
        CGColor(colorSpace: cs, components: [1.0, 0.55, 0.22, 0.95])!,
        CGColor(colorSpace: cs, components: [0.95, 0.30, 0.25, 0.35])!,
        CGColor(colorSpace: cs, components: [0.5, 0.15, 0.35, 0])!,
    ] as CFArray, locations: [0, 0.45, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 150), startRadius: 0,
                           endCenter: CGPoint(x: 512, y: 150), endRadius: 520, options: [])
    // Sun disc on the horizon.
    let sunR: CGFloat = 150
    let sun = CGGradient(colorsSpace: cs, colors: [
        CGColor(colorSpace: cs, components: [1.0, 0.86, 0.55, 1])!,
        CGColor(colorSpace: cs, components: [1.0, 0.52, 0.22, 1])!,
    ] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: 512 - sunR, y: 210 - sunR, width: 2 * sunR, height: 2 * sunR)); ctx.clip()
    ctx.drawLinearGradient(sun, start: CGPoint(x: 512, y: 210 + sunR), end: CGPoint(x: 512, y: 210 - sunR), options: [])
    ctx.restoreGState()
    // Horizon: a dark band the sun sinks behind.
    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.02, 0.02, 0.04, 1])!)
    ctx.fill(CGRect(x: body.minX, y: body.minY, width: body.width, height: 110))
    ctx.setFillColor(CGColor(colorSpace: cs, components: [1.0, 0.62, 0.3, 0.55])!)
    ctx.fill(CGRect(x: body.minX, y: 209, width: body.width, height: 2.5))

    // The island at the zenith: black pill, faint rim, camera, and an amber live activity.
    let island = CGRect(x: 512 - 230, y: 700, width: 460, height: 120)
    let pill = CGPath(roundedRect: island, cornerWidth: 60, cornerHeight: 60, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: CGColor(gray: 0, alpha: 0.6))
    ctx.addPath(pill); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(pill); ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.10)); ctx.setLineWidth(3); ctx.strokePath()
    // Camera lens, centred.
    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.09, 0.10, 0.16, 1])!)
    ctx.fillEllipse(in: CGRect(x: 512 - 20, y: 760 - 20, width: 40, height: 40))
    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.25, 0.32, 0.6, 0.8])!)
    ctx.fillEllipse(in: CGRect(x: 512 - 7, y: 760 + 1, width: 12, height: 12))
    // Left ear: a ring (an activity's progress); right ear: three live bars.
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 0.6, 0.25, 1])!)
    ctx.setLineWidth(9); ctx.setLineCap(.round)
    ctx.addArc(center: CGPoint(x: 512 - 150, y: 760), radius: 26, startAngle: .pi / 2, endAngle: .pi / 2 - 1.5 * .pi, clockwise: true)
    ctx.strokePath()
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 0.6, 0.25, 0.25])!)
    ctx.addArc(center: CGPoint(x: 512 - 150, y: 760), radius: 26, startAngle: .pi / 2 - 1.5 * .pi, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
    ctx.strokePath()
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 0.6, 0.25, 1])!)
    ctx.setLineWidth(12)
    for (i, h) in [30.0, 54.0, 38.0].enumerated() {
        let x = 512 + 125 + CGFloat(i) * 24
        ctx.move(to: CGPoint(x: x, y: 760 - h / 2)); ctx.addLine(to: CGPoint(x: x, y: 760 + h / 2))
    }
    ctx.strokePath()
    // A few stars.
    for (x, y, r, a) in [(230.0, 600.0, 4.0, 0.7), (790, 620, 3, 0.55), (320, 860, 3, 0.5), (720, 520, 2.5, 0.45),
                         (180, 430, 2.5, 0.35), (850, 440, 3.5, 0.4), (600, 600, 2, 0.35)] {
        ctx.setFillColor(CGColor(gray: 1, alpha: a))
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
    // Inner highlight along the top edge.
    ctx.restoreGState()
    ctx.addPath(squircle(body.insetBy(dx: 1.5, dy: 1.5), radius: 184))
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.08)); ctx.setLineWidth(3); ctx.strokePath()
    return ctx.makeImage()!
}

// MARK: - Alternatives

let cs = CGColorSpace(name: CGColorSpace.displayP3)!
func p3(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, a])! }
let body = CGRect(x: 100, y: 100, width: 824, height: 824)

/// Canvas with the drop-shadowed squircle filled by `fill`, clipped for `draw`.
func canvas(fill: (CGContext) -> Void, draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let shape = squircle(body, radius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(shape); ctx.setFillColor(CGColor(gray: 0.05, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    fill(ctx)
    draw(ctx)
    ctx.restoreGState()
    ctx.addPath(squircle(body.insetBy(dx: 1.5, dy: 1.5), radius: 184))
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.10)); ctx.setLineWidth(3); ctx.strokePath()
    return ctx.makeImage()!
}

func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)! }

/// An island hanging from the top edge like the notch (square top, round bottom).
func notchPath(_ r: CGRect, radius: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: r.minX, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
    p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + radius, y: r.minY), radius: radius)
    p.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
    p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + radius), radius: radius)
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
    p.closeSubpath()
    return p
}

/// B · Glow: a black island at the top edge spilling warm light down a dark tile.
func glow() -> CGImage {
    canvas(fill: { ctx in
        ctx.drawLinearGradient(gradient([p3(0.10, 0.10, 0.12), p3(0.03, 0.03, 0.04)], [0, 1]),
                               start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    }, draw: { ctx in
        let c = CGPoint(x: 512, y: 760)
        for (dx, col, r) in [(-150.0, p3(1.0, 0.45, 0.15, 0.85), 420.0), (0, p3(1.0, 0.25, 0.45, 0.8), 470), (160, p3(0.45, 0.3, 1.0, 0.85), 430)] {
            let g = gradient([col, col.copy(alpha: 0)!], [0, 1])
            let cc = CGPoint(x: c.x + dx, y: c.y)
            ctx.drawRadialGradient(g, startCenter: cc, startRadius: 0, endCenter: cc, endRadius: r, options: [])
        }
        let island = CGRect(x: 512 - 250, y: 690, width: 500, height: 240)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 40, color: p3(1, 0.5, 0.4, 0.6))
        ctx.addPath(notchPath(island, radius: 70)); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.setFillColor(p3(0.10, 0.11, 0.16)); ctx.fillEllipse(in: CGRect(x: 512 - 18, y: 770, width: 36, height: 36))
    })
}

/// C · Zenith: the sun's path arcing over a night sky, peaking inside the island.
func arc() -> CGImage {
    canvas(fill: { ctx in
        ctx.drawLinearGradient(gradient([p3(0.10, 0.12, 0.30), p3(0.04, 0.04, 0.10)], [0, 1]),
                               start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    }, draw: { ctx in
        // Sun path: a thin glowing arc from the lower corners to the top.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 150, y: 200))
        path.addQuadCurve(to: CGPoint(x: 874, y: 200), control: CGPoint(x: 512, y: 1200))
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 24, color: p3(1, 0.6, 0.3, 0.9))
        ctx.addPath(path); ctx.setStrokeColor(p3(1, 0.72, 0.4, 0.9)); ctx.setLineWidth(10); ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [2, 34]); ctx.strokePath()
        ctx.restoreGState()
        let island = CGRect(x: 512 - 170, y: 650, width: 340, height: 120)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: CGColor(gray: 0, alpha: 0.7))
        ctx.addPath(CGPath(roundedRect: island, cornerWidth: 60, cornerHeight: 60, transform: nil)); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath()
        ctx.restoreGState()
        // The sun at its zenith, in the island's ear.
        let sc = CGPoint(x: 512 + 95, y: 710)
        ctx.drawRadialGradient(gradient([p3(1, 0.8, 0.45, 0.9), p3(1, 0.5, 0.2, 0)], [0, 1]), startCenter: sc, startRadius: 0, endCenter: sc, endRadius: 90, options: [])
        ctx.drawRadialGradient(gradient([p3(1, 0.95, 0.75), p3(1, 0.62, 0.25)], [0, 1]), startCenter: sc, startRadius: 0, endCenter: sc, endRadius: 34, options: [])
        ctx.setFillColor(p3(0.10, 0.11, 0.18)); ctx.fillEllipse(in: CGRect(x: 512 - 95 - 18, y: 692, width: 36, height: 36))
        for (x, y, r, a) in [(250.0, 520.0, 4.0, 0.6), (780, 560, 3, 0.5), (360, 380, 3, 0.4), (680, 360, 2.5, 0.4), (520, 470, 2, 0.3)] {
            ctx.setFillColor(CGColor(gray: 1, alpha: a)); ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
    })
}

/// D · Panel: the open island on a bright tile: album art, a title, live bars and a scrubber.
func panel() -> CGImage {
    canvas(fill: { ctx in
        ctx.drawLinearGradient(gradient([p3(0.98, 0.98, 1.0), p3(0.80, 0.82, 0.88)], [0, 1]),
                               start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    }, draw: { ctx in
        let panel = CGRect(x: 512 - 330, y: 400, width: 660, height: 524)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: CGColor(gray: 0, alpha: 0.35))
        ctx.addPath(notchPath(panel, radius: 110)); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath()
        ctx.restoreGState()
        // Album art.
        let art = CGRect(x: 232, y: 600, width: 200, height: 200)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: art, cornerWidth: 36, cornerHeight: 36, transform: nil)); ctx.clip()
        ctx.drawLinearGradient(gradient([p3(1, 0.42, 0.3), p3(0.85, 0.2, 0.6), p3(0.35, 0.25, 0.95)], [0, 0.5, 1]),
                               start: CGPoint(x: art.minX, y: art.maxY), end: CGPoint(x: art.maxX, y: art.minY), options: [])
        ctx.restoreGState()
        // Title and artist lines.
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.92)); ctx.fill(CGRect(x: 470, y: 745, width: 200, height: 26).insetBy(dx: 0, dy: 0))
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.45)); ctx.fill(CGRect(x: 470, y: 700, width: 140, height: 20))
        // Bars.
        ctx.setStrokeColor(p3(1, 0.45, 0.35)); ctx.setLineWidth(16); ctx.setLineCap(.round)
        for (i, h) in [40.0, 76.0, 52.0].enumerated() {
            let x = 735 + CGFloat(i) * 30
            ctx.move(to: CGPoint(x: x, y: 760 - h / 2)); ctx.addLine(to: CGPoint(x: x, y: 760 + h / 2))
        }
        ctx.strokePath()
        // Scrubber.
        ctx.setLineWidth(14)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.25)); ctx.move(to: CGPoint(x: 232, y: 520)); ctx.addLine(to: CGPoint(x: 792, y: 520)); ctx.strokePath()
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95)); ctx.move(to: CGPoint(x: 232, y: 520)); ctx.addLine(to: CGPoint(x: 520, y: 520)); ctx.strokePath()
    })
}

func write(_ img: CGImage, px: Int, name: String) {
    let rep = NSBitmapImageRep(cgImage: img)
    let small = NSImage(size: NSSize(width: px, height: px))
    small.addRepresentation(rep)
    let target = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: target)
    NSGraphicsContext.current?.imageInterpolation = .high
    small.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    try! target.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
}

let img: CGImage = switch style {
case "sunrise": sunrise()
case "arc": arc()
case "panel": panel()
default: glow()
}
var images: [String] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
        write(img, px: pt * scale, name: name)
        images.append(#"{ "idiom": "mac", "size": "\#(pt)x\#(pt)", "scale": "\#(scale)x", "filename": "\#(name)" }"#)
    }
}
let json = "{\n  \"images\": [\n    " + images.joined(separator: ",\n    ") + "\n  ],\n  \"info\": { \"version\": 1, \"author\": \"xcode\" }\n}\n"
try! json.write(toFile: "\(out)/Contents.json", atomically: true, encoding: .utf8)
print("wrote \(images.count) icons to \(out)")
