// Draws the app icon and writes an .iconset folder. Run by scripts/build.sh.
// Sun and sound waves are drawn by hand: SF Symbols may not be used in app icons.
import AppKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <output.iconset>\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func icon(pixels: Int) -> Data {
    let size = CGFloat(pixels)
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    defer { NSGraphicsContext.restoreGraphicsState() }

    // macOS icon grid: the tile fills 824 of 1024 points.
    let inset = size * 100 / 1024
    let tile = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = size * 0.02
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.01)
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(colors: [
        NSColor(calibratedRed: 1.00, green: 0.62, blue: 0.20, alpha: 1),
        NSColor(calibratedRed: 0.95, green: 0.30, blue: 0.50, alpha: 1),
        NSColor(calibratedRed: 0.36, green: 0.30, blue: 0.95, alpha: 1),
    ])!.draw(in: shape, angle: -45)

    // Left: a sun. Right: three sound waves. White on the gradient.
    let u = tile.width / 100
    let sun = NSPoint(x: tile.minX + 34 * u, y: tile.midY)
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: sun.x - 12 * u, y: sun.y - 12 * u, width: 24 * u, height: 24 * u)).fill()
    NSColor.white.setStroke()
    for k in 0..<8 {
        let angle = Double(k) * .pi / 4
        let ray = NSBezierPath()
        ray.move(to: NSPoint(x: sun.x + CGFloat(cos(angle)) * 18 * u, y: sun.y + CGFloat(sin(angle)) * 18 * u))
        ray.line(to: NSPoint(x: sun.x + CGFloat(cos(angle)) * 25 * u, y: sun.y + CGFloat(sin(angle)) * 25 * u))
        ray.lineWidth = 5 * u
        ray.lineCapStyle = .round
        ray.stroke()
    }
    for (index, radius) in [12.0, 22.0, 32.0].enumerated() {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: NSPoint(x: tile.minX + 50 * u, y: tile.midY), radius: CGFloat(radius) * u,
                      startAngle: -40, endAngle: 40)
        arc.lineWidth = 6 * u
        arc.lineCapStyle = .round
        NSColor.white.withAlphaComponent(1 - CGFloat(index) * 0.2).setStroke()
        arc.stroke()
    }
    return bitmap.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try icon(pixels: base).write(to: output.appendingPathComponent("icon_\(base)x\(base).png"))
    try icon(pixels: base * 2).write(to: output.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
