import AppKit
func px(_ p: String) -> NSBitmapImageRep { NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: p)))! }
let a = px(CommandLine.arguments[1]), b = px(CommandLine.arguments[2])
var diff = 0, maxd = 0
for y in 0..<a.pixelsHigh { for x in 0..<a.pixelsWide {
  let ca = a.colorAt(x: x, y: y)!, cb = b.colorAt(x: x, y: y)!
  let d = Int(abs(ca.redComponent - cb.redComponent) * 255 + abs(ca.greenComponent - cb.greenComponent) * 255 + abs(ca.blueComponent - cb.blueComponent) * 255)
  if d > 6 { diff += 1 }; maxd = max(maxd, d)
}}
print("pixels differing:", diff, "of", a.pixelsWide * a.pixelsHigh, "max delta:", maxd)
