// Renders Resources/AppIcon.icns and the website icon. Run: swift Scripts/make-icon.swift
import AppKit

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)

    // macOS icon grid: 824pt rounded square centred on a 1024 canvas.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let drop = NSShadow()
    drop.shadowColor = NSColor.black.withAlphaComponent(0.3)
    drop.shadowBlurRadius = 24
    drop.shadowOffset = NSSize(width: 0, height: -10)
    drop.set()
    NSColor.black.setFill()
    tilePath.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(colors: [NSColor(srgbRed: 0.33, green: 0.24, blue: 0.93, alpha: 1),
                        NSColor(srgbRed: 0.20, green: 0.56, blue: 1.00, alpha: 1)])!
        .draw(in: tilePath, angle: 60)

    // Soft top highlight.
    NSGraphicsContext.saveGraphicsState()
    tilePath.addClip()
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.18), NSColor.white.withAlphaComponent(0)])!
        .draw(in: CGRect(x: tile.minX, y: tile.midY, width: tile.width, height: tile.height / 2), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Snapped layout: a full left half and two right quarters.
    let inset: CGFloat = 170, gap: CGFloat = 36, r: CGFloat = 44
    let area = tile.insetBy(dx: inset, dy: inset)
    let half = (area.width - gap) / 2, quarter = (area.height - gap) / 2
    let left = CGRect(x: area.minX, y: area.minY, width: half, height: area.height)
    let topRight = CGRect(x: area.minX + half + gap, y: area.minY + quarter + gap, width: half, height: quarter)
    let bottomRight = CGRect(x: area.minX + half + gap, y: area.minY, width: half, height: quarter)

    NSGraphicsContext.saveGraphicsState()
    let paneShadow = NSShadow()
    paneShadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    paneShadow.shadowBlurRadius = 18
    paneShadow.shadowOffset = NSSize(width: 0, height: -8)
    paneShadow.set()
    NSColor.white.setFill()
    NSBezierPath(roundedRect: left, xRadius: r, yRadius: r).fill()
    NSColor.white.withAlphaComponent(0.92).setFill()
    NSBezierPath(roundedRect: topRight, xRadius: r, yRadius: r).fill()
    NSColor.white.withAlphaComponent(0.55).setFill()
    NSBezierPath(roundedRect: bottomRight, xRadius: r, yRadius: r).fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(size)x\(size).png" : "icon_\(size)x\(size)@2x.png"
        try! render(size * scale).representation(using: .png, properties: [:])!
            .write(to: iconset.appendingPathComponent(name))
    }
}
let resources = root.appendingPathComponent("Resources")
try! FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try! iconutil.run()
iconutil.waitUntilExit()
let docs = root.appendingPathComponent("public/docs")
if FileManager.default.fileExists(atPath: docs.path) {
    try! render(512).representation(using: .png, properties: [:])!.write(to: docs.appendingPathComponent("icon.png"))
}
print("Wrote Resources/AppIcon.icns")
