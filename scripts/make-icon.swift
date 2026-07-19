// Generates the Loopa app icon programmatically — the loop + waveform mark
// (orange on warm black) drawn with AppKit, no binary assets in the repo.
//
//   swift scripts/make-icon.swift <output.iconset-dir>
//
// build-app.sh runs this and then `iconutil -c icns` to produce AppIcon.icns.
import AppKit

let accent = NSColor(srgbRed: 0xF9 / 255, green: 0x8A / 255, blue: 0x34 / 255, alpha: 1)
let background = NSColor(srgbRed: 0x0B / 255, green: 0x0A / 255, blue: 0x08 / 255, alpha: 1)

/// Draws the mark at a given pixel size. Geometry is the product logo's
/// 40×40 viewbox (see web/components/logo.tsx), converted to y-up.
func render(size: Int) -> NSBitmapImageRep? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context

    let canvas = CGFloat(size)

    // macOS-style rounded square, inset like a normal icon grid.
    let plate = NSRect(x: canvas * 0.08, y: canvas * 0.08, width: canvas * 0.84, height: canvas * 0.84)
    background.setFill()
    NSBezierPath(roundedRect: plate, xRadius: plate.width * 0.225, yRadius: plate.width * 0.225).fill()

    // The mark occupies the central ~60% of the canvas.
    let scale = canvas * 0.62 / 40
    let offset = (canvas - 40 * scale) / 2
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: offset + x * scale, y: offset + (40 - y) * scale) // svg y-down → y-up
    }

    accent.set()

    // Open loop: clockwise from the top, gap at the upper left.
    let arc = NSBezierPath()
    arc.lineWidth = 3.2 * scale
    arc.lineCapStyle = .round
    arc.appendArc(withCenter: point(20, 20), radius: 16 * scale, startAngle: 90, endAngle: 152.5, clockwise: true)
    arc.stroke()

    // Playhead arrow in the gap.
    let playhead = NSBezierPath()
    playhead.move(to: point(4.2, 6.6))
    playhead.line(to: point(5.8, 12.6))
    playhead.line(to: point(11.4, 10.2))
    playhead.close()
    playhead.fill()

    // Waveform bars inside the loop; the last one fades like the logo.
    let bars: [(x: CGFloat, y: CGFloat, h: CGFloat, alpha: CGFloat)] = [
        (14, 17, 6, 1), (18.7, 13, 14, 1), (23.4, 16, 8, 1), (28.1, 18.5, 3, 0.6),
    ]
    for bar in bars {
        accent.withAlphaComponent(bar.alpha).setFill()
        let origin = point(bar.x, bar.y + bar.h)
        let rect = NSRect(x: origin.x, y: origin.y, width: 2.6 * scale, height: bar.h * scale)
        NSBezierPath(roundedRect: rect, xRadius: 1.3 * scale, yRadius: 1.3 * scale).fill()
    }

    context.flushGraphics()
    return rep
}

func write(_ rep: NSBitmapImageRep, to url: URL) throws {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "make-icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG encoding failed"])
    }
    try data.write(to: url)
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: swift scripts/make-icon.swift <output.iconset-dir>\n".utf8))
    exit(64)
}
let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

// Standard iconset inventory: (point size, scale) → pixel size.
let entries: [(points: Int, scale: Int)] = [
    (16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2),
]
for entry in entries {
    let pixels = entry.points * entry.scale
    guard let rep = render(size: pixels) else {
        FileHandle.standardError.write(Data("error: could not render \(pixels)px icon\n".utf8))
        exit(1)
    }
    let suffix = entry.scale == 2 ? "@2x" : ""
    let name = "icon_\(entry.points)x\(entry.points)\(suffix).png"
    do {
        try write(rep, to: outputDir.appendingPathComponent(name))
    } catch {
        FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
print("Wrote iconset to \(outputDir.path)")
