import CoreGraphics
import Foundation
import ImageIO
import IslandCore

/// Album art: decoded once per track, downsampled for the island (the panel shows it at 88pt), and
/// reduced to one accent colour that stays readable on black (PLAN.md §5.3).
public enum Artwork {
    public static func decode(_ data: Data, maxPixels: Int = 256) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// The most saturated common colour, lifted so it reads on black. nil for greyscale art.
    public static func accent(of image: CGImage) -> ActivityTint? {
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var samples: [(Double, Double, Double)] = []
        for i in stride(from: 0, to: pixels.count, by: 4) {
            samples.append((Double(pixels[i]) / 255, Double(pixels[i + 1]) / 255, Double(pixels[i + 2]) / 255))
        }
        return accent(samples: samples)
    }

    /// Pure part of `accent(of:)`: weights each sample by saturation × brightness, lifts the result
    /// to HSB brightness ≥ 0.85 and saturation ≥ 0.45, then mixes toward white until it reaches
    /// 4.5:1 contrast on black (WCAG relative luminance ≥ 0.175). HSB brightness alone isn't
    /// luminance: a pure blue at V = 0.85 is only about 2:1 on black.
    public static func accent(samples: [(Double, Double, Double)]) -> ActivityTint? {
        var wr = 0.0, wg = 0.0, wb = 0.0, wsum = 0.0
        for (r, g, b) in samples {
            let mx = max(r, g, b), mn = min(r, g, b)
            let sat = mx == 0 ? 0 : (mx - mn) / mx
            let w = sat * sat * mx
            wr += r * w; wg += g * w; wb += b * w; wsum += w
        }
        guard wsum > 0.02 else { return nil }
        var (h, s, v) = hsb(wr / wsum, wg / wsum, wb / wsum)
        guard s > 0.12 else { return nil }
        s = max(s, 0.45)
        v = max(v, 0.85)
        var (r, g, b) = rgb(h, s, v)
        var t = 0.0
        while luminance(r, g, b) < 0.175, t < 1 {
            t += 0.05
            let (r0, g0, b0) = rgb(h, s, v)
            r = r0 + (1 - r0) * t; g = g0 + (1 - g0) * t; b = b0 + (1 - b0) * t
        }
        return ActivityTint(red: r, green: g, blue: b)
    }

    /// WCAG 2 relative luminance of an sRGB colour.
    public static func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// Contrast ratio against pure black (the island).
    public static func contrastOnBlack(_ t: ActivityTint) -> Double { (luminance(t.red, t.green, t.blue) + 0.05) / 0.05 }

    static func hsb(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }

    static func rgb(_ h: Double, _ s: Double, _ v: Double) -> (Double, Double, Double) {
        let i = Int(h * 6) % 6, f = h * 6 - Double(Int(h * 6))
        let p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
        switch i {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}
