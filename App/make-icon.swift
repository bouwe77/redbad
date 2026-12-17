// Makes App/AppIcon.icns from App/logo.jpeg. Run it again after changing the logo: swift App/make-icon.swift
import AppKit

let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let logo = NSImage(contentsOf: folder.appendingPathComponent("logo.jpeg"))!

/// Everything is drawn on a 1024 x 1024 canvas, and scaled to the needed size.
func draw() {
    // The standard macOS shape: 824 wide, with room around it.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSColor.white.setFill()
    tile.fill()
    tile.addClip()
    // Bigger than the tile, because the logo has a wide white border of its own.
    logo.draw(in: NSRect(x: 32, y: 32, width: 960, height: 960))
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Redbad.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
// No 16 and 32: macOS puts a grey frame around those, but not when it scales down the bigger ones itself.
for points in [128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        NSGraphicsContext.current!.imageInterpolation = .high
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw()
        NSGraphicsContext.current!.flushGraphics()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try image.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
let output = folder.appendingPathComponent("AppIcon.icns")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
