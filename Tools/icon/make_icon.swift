// Renders Zenith's app icon (1024 px master) with Core Graphics, then writes every size the
// asset catalog needs. Run: swift Tools/icon/make_icon.swift App/Assets.xcassets/AppIcon.appiconset
//
// The mark: a night sky at the top of a dark squircle, the island (a black pill with the camera
// and a live amber activity in its ear) at the zenith, and the glow of a sun rising beneath it.
import AppKit
import CoreGraphics

let out = CommandLine.arguments.dropFirst().first ?? "AppIcon.appiconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func squircle(_ r: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func master() -> CGImage {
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

let img = master()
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
