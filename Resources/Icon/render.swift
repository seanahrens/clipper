import AppKit
let dir = CommandLine.arguments[1]
func load(_ n: String) -> NSImage { NSImage(contentsOfFile: "\(dir)/\(n).svg")! }
let v = ["large": load("large"), "medium": load("medium"), "small": load("small")]
func render(_ px: Int) -> Data {
    let body = Double(px) * 824 / 1024
    let key = px >= 512 ? "large" : px >= 128 ? "medium" : "small"
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    let sh = NSShadow()
    sh.shadowColor = NSColor.black.withAlphaComponent(0.3)
    sh.shadowOffset = NSSize(width: 0, height: -Double(px) * 10 / 1024)
    sh.shadowBlurRadius = Double(px) * 20 / 1024
    sh.set()
    let o = (Double(px) - body) / 2
    v[key]!.draw(in: NSRect(x: o, y: o + Double(px) * 6 / 1024, width: body, height: body))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
let set = "\(dir)/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try! render(s).write(to: URL(fileURLWithPath: "\(set)/icon_\(s)x\(s).png"))
    try! render(s * 2).write(to: URL(fileURLWithPath: "\(set)/icon_\(s)x\(s)@2x.png"))
}
// Preview sheet: 1024, then 256 and 128 and 64 at actual pixels
let sheet = NSImage(size: NSSize(width: 1500, height: 1024))
sheet.lockFocus()
NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 1500, height: 1024).fill()
NSImage(data: render(1024))!.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
var y = 700.0
for s in [256, 128, 64] { NSImage(data: render(s))!.draw(in: NSRect(x: 1080, y: y, width: Double(s), height: Double(s))); y -= Double(s) + 40 }
sheet.unlockFocus()
let r = NSBitmapImageRep(data: sheet.tiffRepresentation!)!
try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/preview.png"))
