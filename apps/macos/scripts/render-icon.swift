// Renders Shuin's app icon (ADR-006: a shuin-red disc with a ring pressed into it, on paper) as a macOS
// iconset. Drawn in code so the icon has one source and no binary in the repo.
//   swift apps/macos/scripts/render-icon.swift <out.iconset>
import AppKit

let paper = NSColor(srgbRed: 0xFA / 255, green: 0xF8 / 255, blue: 0xF4 / 255, alpha: 1)
let shuin = NSColor(srgbRed: 0xB4 / 255, green: 0x41 / 255, blue: 0x2C / 255, alpha: 1)
let shuinDeep = NSColor(srgbRed: 0x8E / 255, green: 0x30 / 255, blue: 0x1F / 255, alpha: 1)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    // Apple's grid: the tile is 824 of 1024 with a ~185 corner radius, leaving room for the shadow.
    let tile = NSRect(x: s * 0.0977, y: s * 0.0977, width: s * 0.8047, height: s * 0.8047)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    shadow.shadowBlurRadius = s * 0.025
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    paper.setFill()
    NSBezierPath(roundedRect: tile, xRadius: s * 0.18, yRadius: s * 0.18).fill()
    NSGraphicsContext.restoreGraphicsState()

    let center = NSPoint(x: s / 2, y: s / 2)
    let r = s * 0.25
    let disc = NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
    NSGradient(starting: shuin, ending: shuinDeep)!.draw(in: disc, angle: -90)
    let ring = NSBezierPath(
        ovalIn: NSRect(x: center.x - r * 0.52, y: center.y - r * 0.52, width: r * 1.04, height: r * 1.04))
    ring.lineWidth = r * 0.14
    paper.setStroke()
    ring.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try render(points).write(to: out.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(points * 2).write(to: out.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
