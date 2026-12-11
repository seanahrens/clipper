// Renders AppIcon.svg into AppIcon.iconset, adding the soft macOS drop shadow.
// Usage: swiftc render.swift -o /tmp/render && /tmp/render "$PWD"
import AppKit
let dir = CommandLine.arguments[1]
let svg = NSImage(contentsOfFile: "\(dir)/AppIcon.svg")!
func render(_ px: Int) -> Data {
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
    // The SVG is already on the macOS icon grid (an 824 px tile in a 1024 px canvas).
    svg.draw(in: NSRect(x: 0, y: Double(px) * 6 / 1024, width: Double(px), height: Double(px)))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
let set = "\(dir)/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try! render(s).write(to: URL(fileURLWithPath: "\(set)/icon_\(s)x\(s).png"))
    try! render(s * 2).write(to: URL(fileURLWithPath: "\(set)/icon_\(s)x\(s)@2x.png"))
}
try! render(1024).write(to: URL(fileURLWithPath: "\(dir)/preview.png"))
