import AppKit
// Renders each variant into a macOS-style icon: body is 824/1024 of the canvas, with a soft shadow.
let dir = CommandLine.arguments[1]
func load(_ n: String) -> NSImage { NSImage(contentsOfFile: "\(dir)/\(n).svg")! }
let variants = ["main": load("main"), "s128": load("s128"), "s64": load("s64"), "s32": load("s32")]
func render(_ px: Int) -> Data {
    let body = Double(px) * 824 / 1024
    let key = body >= 180 ? "main" : body >= 90 ? "s128" : body >= 45 ? "s64" : "s32"
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -Double(px) * 10 / 1024)
    shadow.shadowBlurRadius = Double(px) * 20 / 1024
    shadow.set()
    let o = (Double(px) - body) / 2
    variants[key]!.draw(in: NSRect(x: o, y: o + Double(px) * 6 / 1024, width: body, height: body))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
let set = "\(dir)/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try! render(s).write(to: URL(fileURLWithPath: "\(set)/icon_\(s)x\(s).png"))
    try! render(s * 2).write(to: URL(fileURLWithPath: "\(set)/icon_\(s)x\(s)@2x.png"))
}
try! render(1024).write(to: URL(fileURLWithPath: "\(dir)/preview-1024.png"))
