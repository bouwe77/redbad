// Makes App/AppIcon.icns, and App/icon.png for the README, from App/logo.jpeg.
// Run it again after changing the logo: swift App/make-icon.swift
import AppKit

import CoreImage

let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
/// The same red as NSColor.redbad in the app.
let red = NSColor(srgbRed: 0.84, green: 0.11, blue: 0.14, alpha: 1)

/// The dark lines of logo.jpeg in white, on a transparent background.
let logo: NSImage = {
    let photo = CIImage(contentsOf: folder.appendingPathComponent("logo.jpeg"))!
    let mask = photo.applyingFilter("CIColorInvert").applyingFilter("CIMaskToAlpha")
    let lines = CIImage(color: .white).cropped(to: photo.extent).applyingFilter(
        "CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: mask]
    )
    let image = NSImage(size: photo.extent.size)
    image.addRepresentation(NSCIImageRep(ciImage: lines))
    return image
}()

/// Everything is drawn on a 1024 x 1024 canvas, and scaled to the needed size.
func draw() {
    // The standard macOS shape: 824 wide, with room around it.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    red.setFill()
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
        let png = image.representation(using: .png, properties: [:])!
        try png.write(to: iconset.appendingPathComponent(name))
        if pixels == 512 && scale == 2 { try png.write(to: folder.appendingPathComponent("icon.png")) }
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
let output = folder.appendingPathComponent("AppIcon.icns")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
