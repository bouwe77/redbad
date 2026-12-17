// Draws App/AppIcon.icns. Run it again after changing the design: swift App/make-icon.swift
import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

/// Everything is drawn on a 1024 x 1024 canvas, and scaled to the needed size.
func draw() {
    // The standard macOS shape: 824 wide, with room around it.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0x2B3350), ending: color(0x10131F))!.draw(in: tile, angle: -90)

    // Crown: five points, with a ball on each.
    let points: [(x: CGFloat, y: CGFloat)] = [(282, 716), (397, 752), (512, 796), (627, 752), (742, 716)]
    let valleys: [(x: CGFloat, y: CGFloat)] = [(356, 622), (456, 640), (568, 640), (668, 622)]
    var crown = NSBezierPath()
    crown.move(to: NSPoint(x: 326, y: 500))
    for (index, point) in points.enumerated() {
        crown.line(to: NSPoint(x: point.x, y: point.y))
        if index < valleys.count { crown.line(to: NSPoint(x: valleys[index].x, y: valleys[index].y)) }
    }
    crown.line(to: NSPoint(x: 698, y: 500))
    crown.close()
    // Same drawing direction as the balls. Otherwise the overlap becomes a hole.
    crown = crown.reversed
    for point in points {
        crown.append(NSBezierPath(ovalIn: NSRect(x: point.x - 27, y: point.y - 14, width: 54, height: 54)))
    }
    crown.windingRule = .nonZero
    NSGradient(starting: color(0xFFE08A), ending: color(0xE09A1F))!.draw(in: crown, angle: -90)
    color(0xB87412).setFill()
    NSBezierPath(roundedRect: NSRect(x: 326, y: 528, width: 372, height: 20), xRadius: 10, yRadius: 10).fill()

    // Prompt: >_
    let prompt = NSBezierPath()
    prompt.move(to: NSPoint(x: 366, y: 406))
    prompt.line(to: NSPoint(x: 462, y: 322))
    prompt.line(to: NSPoint(x: 366, y: 238))
    prompt.move(to: NSPoint(x: 530, y: 238))
    prompt.line(to: NSPoint(x: 666, y: 238))
    prompt.lineWidth = 52
    prompt.lineCapStyle = .round
    prompt.lineJoinStyle = .round
    color(0xF2F4FA).setStroke()
    prompt.stroke()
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
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw()
        NSGraphicsContext.current!.flushGraphics()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try image.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
let output = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("AppIcon.icns")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
